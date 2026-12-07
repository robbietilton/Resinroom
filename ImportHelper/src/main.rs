use std::{collections::HashMap, fs, io::{BufWriter, Write, Seek, SeekFrom}, path::Path};
use truck_assembly::assy::*;
use truck_meshalgo::prelude::*;
use truck_topology::compress::CompressedShell;
use truck_stepio::r#in::{convert::*, step_geometry::{Curve3D, Surface}, *};

const MAX_TRIANGLES: usize = 5_000_000;
/// How far a STEP surface's triangles may stray from the true curve, in millimetres. 5 µm is a fraction of a
/// printer pixel and layer, so faceting never reaches the print; each halving roughly doubles the triangles.
const STEP_TOLERANCE_MM: f64 = 0.005;
type Result<T> = std::result::Result<T, String>;
struct Output { writer: BufWriter<fs::File>, triangles: usize, weld: Option<Weld> }
/// Merges points closer than a tenth of a micron (mm). CAD kernels leave rounding dust where faces meet, such as a
/// seam at z = 0 on one side and 5e-20 on the other, which the app's exact check would count as an open edge.
#[derive(Default)]
struct Weld { cells: HashMap<[i64; 3], Vec<[f64; 3]>> }
impl Weld {
    const REACH: f64 = 1.0e-4;
    fn point(&mut self, p: [f64; 3]) -> [f64; 3] {
        let cell = p.map(|x| (x / Self::REACH).floor() as i64);
        for dx in -1..=1 { for dy in -1..=1 { for dz in -1..=1 {
            let near = [cell[0] + dx, cell[1] + dy, cell[2] + dz];
            if let Some(q) = self.cells.get(&near).and_then(|points| points.iter()
                .find(|q| (0..3).map(|i| (q[i] - p[i]).powi(2)).sum::<f64>() <= Self::REACH * Self::REACH)) { return *q; }
        }}}
        self.cells.entry(cell).or_default().push(p);
        p
    }
}
impl Output {
    fn triangle(&mut self, p: [[f64;3];3]) -> Result<()> {
        if self.triangles >= MAX_TRIANGLES { return Err("The file exceeds five million triangles.".into()); }
        if p.iter().flatten().any(|x| !x.is_finite() || x.abs() > 1.0e9) { return Err("Invalid or excessively large coordinates.".into()); }
        let p = match &mut self.weld { Some(weld) => p.map(|q| weld.point(q)), None => p };
        let u = [p[1][0]-p[0][0],p[1][1]-p[0][1],p[1][2]-p[0][2]];
        let v = [p[2][0]-p[0][0],p[2][1]-p[0][1],p[2][2]-p[0][2]];
        let n = [u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]];
        if n.iter().map(|x|x*x).sum::<f64>() <= 1.0e-16 { return Ok(()); }
        self.writer.write_all(&[0u8;12]).map_err(|e|e.to_string())?;
        for v in p { for x in v { self.writer.write_all(&(x as f32).to_le_bytes()).map_err(|e|e.to_string())?; } }
        self.writer.write_all(&[0u8;2]).map_err(|e|e.to_string())?;
        self.triangles += 1; Ok(())
    }
}
fn fbx(input: &str, output: &mut Output) -> Result<()> {
    // The app shows "progress <fraction>" lines on stdout as its import bar; reading the file is nearly all the work.
    let mut shown = -1.0f64;
    let mut report = |p: &ufbx::Progress| {
        if p.bytes_total > 0 {
            let fraction = p.bytes_read as f64 / p.bytes_total as f64 * 0.9;
            if fraction - shown >= 0.01 { shown = fraction; let _ = writeln!(std::io::stdout(), "progress {fraction:.3}"); }
        }
        ufbx::ProgressResult::Continue
    };
    let opts = ufbx::LoadOpts {
        target_axes: ufbx::CoordinateAxes::right_handed_z_up(), target_unit_meters: 0.001,
        ignore_animation: true, ignore_embedded: true, load_external_files: false,
        temp_allocator: ufbx::AllocatorOpts { memory_limit: 768*1024*1024, ..Default::default() },
        result_allocator: ufbx::AllocatorOpts { memory_limit: 768*1024*1024, ..Default::default() },
        progress_cb: ufbx::ProgressCb::Mut(&mut report), progress_interval_hint: 1 << 20,
        ..Default::default()
    };
    let scene = ufbx::load_file(input, opts).map_err(|e|format!("FBX: {e:?}"))?;
    let mut indices = Vec::new();
    for node in scene.nodes.iter() {
        let Some(mesh) = &node.mesh else { continue };
        if output.triangles + mesh.num_triangles > MAX_TRIANGLES { return Err("The file exceeds five million triangles.".into()); }
        let m = &node.geometry_to_world;
        let determinant = m.m00*(m.m11*m.m22-m.m12*m.m21)-m.m01*(m.m10*m.m22-m.m12*m.m20)+m.m02*(m.m10*m.m21-m.m11*m.m20);
        for face in mesh.faces.iter() {
            let count = ufbx::triangulate_face_vec(&mut indices,mesh,*face) as usize;
            for triangle in indices[..count*3].chunks_exact(3) {
                let mut points = [[0.0;3];3];
                for (i,&index) in triangle.iter().enumerate() {
                    let p = ufbx::transform_position(m,mesh.vertex_position[index as usize]);
                    points[i] = [p.x,p.y,p.z];
                }
                if determinant < 0.0 { points.swap(1,2); }
                output.triangle(points)?;
            }
        }
    }
    Ok(())
}
// Resolve physical length units from STEP entities. Mixed length contexts are rejected rather than mis-scaled.
// Also returns radians per angle unit: CAD apps such as Plasticity work in degrees.
fn step_scale(text: &str) -> Result<(f64,f64)> {
    let entity = regex::Regex::new(r"(?is)#(\d+)\s*=\s*([^;]+);").unwrap();
    let entities: HashMap<u64,String> = entity.captures_iter(text).filter_map(|c|Some((c[1].parse().ok()?,c[2].to_uppercase()))).collect();
    let si = regex::Regex::new(r"SI_UNIT\s*\(\s*(\$|\.[A-Z]+\.)\s*,\s*\.METRE\.\s*\)").unwrap();
    let reference = regex::Regex::new(r"#(\d+)").unwrap();
    let measure = regex::Regex::new(r"LENGTH_MEASURE\s*\(\s*([+\-0-9.E]+)\s*\)").unwrap();
    fn resolve(id: u64, entities: &HashMap<u64,String>, si: &regex::Regex, reference: &regex::Regex, measure: &regex::Regex, depth: usize) -> Result<f64> {
        if depth > 8 { return Err("Invalid STEP unit reference cycle.".into()); }
        let e = entities.get(&id).ok_or("Missing STEP length unit.")?;
        if let Some(c) = si.captures(e) {
            return Ok(match &c[1] { "$"=>1000.0,".MILLI."=>1.0,".CENTI."=>10.0,".DECI."=>100.0,".MICRO."=>0.001,".NANO."=>0.000001,".KILO."=>1_000_000.0,_=>return Err("Unsupported STEP SI length prefix.".into()) });
        }
        if e.contains("CONVERSION_BASED_UNIT") || e.contains("LENGTH_MEASURE_WITH_UNIT") || e.contains("MEASURE_WITH_UNIT") {
            let factor = measure.captures(e).map(|c|c[1].parse::<f64>().map_err(|e|e.to_string())).transpose()?.unwrap_or(1.0);
            let id = reference.captures(e).ok_or("Missing STEP conversion unit.")?[1].parse().map_err(|_|"Invalid unit reference")?;
            return Ok(factor*resolve(id,entities,si,reference,measure,depth+1)?);
        }
        Err("Unsupported STEP length unit.".into())
    }
    let mut scales = Vec::new();
    let mut angles = Vec::new();
    let radians = regex::Regex::new(r"SI_UNIT\s*\(\s*\$\s*,\s*\.RADIAN\.\s*\)").unwrap();
    let angle_measure = regex::Regex::new(r"PLANE_ANGLE_MEASURE\s*\(\s*([+\-0-9.E]+)\s*\)").unwrap();
    // Radians per unit: 1 for radians, or a conversion (DEGREE is 0.0174532925 radians) followed to radians.
    fn resolve_angle(id: u64, entities: &HashMap<u64,String>, radians: &regex::Regex, reference: &regex::Regex, measure: &regex::Regex, depth: usize) -> Result<f64> {
        if depth > 8 { return Err("Invalid STEP unit reference cycle.".into()); }
        let e = entities.get(&id).ok_or("Missing STEP angle unit.")?;
        if radians.is_match(e) { return Ok(1.0); }
        if e.contains("CONVERSION_BASED_UNIT") || e.contains("MEASURE_WITH_UNIT") {
            let factor = measure.captures(e).map(|c|c[1].parse::<f64>().map_err(|e|e.to_string())).transpose()?.unwrap_or(1.0);
            let id = reference.captures(e).ok_or("Missing STEP conversion unit.")?[1].parse().map_err(|_|"Invalid unit reference")?;
            return Ok(factor*resolve_angle(id,entities,radians,reference,measure,depth+1)?);
        }
        Err("Unsupported STEP angle unit.".into())
    }
    let contexts = regex::Regex::new(r"GLOBAL_UNIT_ASSIGNED_CONTEXT\s*\(\s*\(([^)]+)\)\s*\)").unwrap();
    for e in entities.values() {
        for context in contexts.captures_iter(e) {
            for id in reference.captures_iter(&context[1]) {
                let id: u64 = id[1].parse().map_err(|_|"Invalid context unit")?;
                if entities.get(&id).is_some_and(|e|e.contains("PLANE_ANGLE_UNIT")) {
                    angles.push(resolve_angle(id,&entities,&radians,&reference,&angle_measure,0)?);
                }
                if entities.get(&id).is_some_and(|e|e.contains("LENGTH_UNIT")) {
                    scales.push(resolve(id,&entities,&si,&reference,&measure,0)?);
                }
            }
        }
    }
    let scale = *scales.first().ok_or("STEP has no supported physical length unit.")?;
    if !scale.is_finite() || scale <= 0.0 || scales.iter().any(|s|(s-scale).abs()>scale*1.0e-9) { return Err("STEP with mixed length units is not supported yet.".into()); }
    let angle = angles.first().copied().unwrap_or(1.0);
    if !angle.is_finite() || angle <= 0.0 || angles.iter().any(|a|(a-angle).abs()>angle*1.0e-9) { return Err("STEP with mixed angle units is not supported yet.".into()); }
    Ok((scale,angle))
}
/// Meshes a shell to within `tol` (model units) of its surfaces, as triangles facing outward.
///
/// The tessellator fills a face's interior only where the surface itself bends, so a face that's straight one way,
/// such as a cylinder wall, gets interior points only along its top and bottom. Where the face's outline is notched
/// (a hole wall cut by slots), the notches get none, and their triangles cut straight across the curve. Each edge
/// inside a face that strays from the surface is split at the surface, until none does; edges on the face's outline
/// are left alone, so the faces still meet.
///
/// An edge's ends are where its curve says, which can miss the corner the file gives by a micron (a circle's end
/// angle, rounded). Two edges meeting there then leave a sliver of a crack, so each end is put on its corner.
fn mesh_shell(shell: &CompressedShell<Point3, Curve3D, Surface>, tol: f64) -> Result<Vec<[Point3; 3]>> {
    let tessellated = shell.robust_triangulation(tol);
    let exact = |p: Point3| [p.x.to_bits(), p.y.to_bits(), p.z.to_bits()];
    let mut corners = HashMap::<[u64; 3], Point3>::new();
    for edge in &tessellated.edges {
        let (a, b) = (shell.vertices[edge.vertices.0], shell.vertices[edge.vertices.1]);
        for end in [edge.curve.front(), edge.curve.back()] {
            let corner = if end.distance2(a) <= end.distance2(b) { a } else { b };
            if end != corner && end.distance(corner) <= tol { corners.insert(exact(end), corner); }
        }
    }
    let mut triangles = Vec::new();
    for (face, meshed) in shell.faces.iter().zip(&tessellated.faces) {
        let mesh = meshed.surface.as_ref().ok_or("STEP face tessellation failed.")?;
        let (positions, faces) = refine(mesh, &face.surface, tol);
        for t in faces {
            let [a, b, c] = t.map(|i| corners.get(&exact(positions[i])).copied().unwrap_or(positions[i]));
            triangles.push(if meshed.orientation { [a, b, c] } else { [a, c, b] });
        }
    }
    Ok(triangles)
}
fn refine(mesh: &PolygonMesh, surface: &Surface, tol: f64) -> (Vec<Point3>, Vec<[usize; 3]>) {
    let mut positions = mesh.positions().to_vec();
    let mut tris: Vec<[usize; 3]> = mesh.faces().triangle_iter().map(|t| [t[0].pos, t[1].pos, t[2].pos]).collect();
    let mut uv = mesh.uv_coords().to_vec();
    // Only planes, cylinders, cones, spheres and tori: their parameters reach everywhere. A freeform face bends both
    // ways, so the tessellator fills it already, and its outline can sit outside its surface's parameters, where
    // the surface is clamped and a split would land on the wrong point.
    if uv.len() != positions.len() || !matches!(surface, Surface::ElementarySurface(_)) { return (positions, tris); }
    let key = |a: usize, b: usize| if a < b { (a, b) } else { (b, a) };
    // How far the surface is from the straight line or flat triangle between these points.
    let strays = |positions: &[Point3], uv: &[Vector2], points: &[usize]| {
        let n = points.len() as f64;
        let middle = points.iter().fold(Vector2::zero(), |s, &i| s + uv[i]) / n;
        let chord = points.iter().fold(Vector3::zero(), |s, &i| s + positions[i].to_vec()) / n;
        surface.subs(middle.x, middle.y).to_vec().distance(chord) > tol
    };
    // Edges whose midpoint on the surface isn't between their ends are left as the tessellator made them.
    let mut kept = std::collections::HashSet::<(usize, usize)>::new();
    for _ in 0..20 {
        let mut uses = HashMap::<(usize, usize), Vec<usize>>::new();
        for (i, t) in tris.iter().enumerate() { for k in 0..3 { uses.entry(key(t[k], t[(k + 1) % 3])).or_default().push(i); } }
        let inside = |uses: &HashMap<(usize, usize), Vec<usize>>, e: &(usize, usize)| !kept.contains(e) && uses.get(e).is_some_and(|t| t.len() == 2);
        let mut split: Vec<(usize, usize)> = uses.keys().filter(|e| inside(&uses, e) && strays(&positions, &uv, &[e.0, e.1])).copied().collect();
        // A triangle can stray in its middle while its edges don't: split its longest inside edge.
        for t in &tris {
            if !strays(&positions, &uv, t) { continue; }
            let edges = [key(t[0], t[1]), key(t[1], t[2]), key(t[2], t[0])];
            if let Some(e) = edges.iter().filter(|e| inside(&uses, e))
                .max_by(|a, b| positions[a.0].distance2(positions[a.1]).total_cmp(&positions[b.0].distance2(positions[b.1]))) { split.push(*e); }
        }
        split.sort(); split.dedup();
        if split.is_empty() || tris.len() + 2 * split.len() > MAX_TRIANGLES { break; }
        for (a, b) in split {
            let middle = (uv[a] + uv[b]) / 2.0;
            let point = surface.subs(middle.x, middle.y);
            let length = positions[a].distance(positions[b]);
            if point.distance(positions[a]) < length / 4.0 || point.distance(positions[b]) < length / 4.0 { kept.insert((a, b)); continue; }
            let Some(owners) = uses.remove(&(a, b)) else { continue };
            let m = positions.len();
            positions.push(point); uv.push(middle);
            for ti in owners {
                let t = tris[ti];
                let k = (0..3).find(|&k| key(t[k], t[(k + 1) % 3]) == (a, b)).expect("split edge belongs to its triangle");
                let (x, y, c) = (t[k], t[(k + 1) % 3], t[(k + 2) % 3]);
                tris[ti] = [x, m, c];
                let new = tris.len(); tris.push([m, y, c]);
                if let Some(o) = uses.get_mut(&key(y, c)) { for i in o.iter_mut() { if *i == ti { *i = new; } } }
                uses.entry(key(x, m)).or_default().push(ti);
                uses.entry(key(m, y)).or_default().push(new);
                uses.entry(key(m, c)).or_default().extend([ti, new]);
            }
        }
    }
    (positions, tris)
}
fn step(input: &str, output: &mut Output) -> Result<()> {
    output.weld = Some(Weld::default());
    let text = fs::read_to_string(input).map_err(|e|e.to_string())?;
    let (scale,angle) = step_scale(&text)?;
    // The reader takes angles as radians. A cone's half-angle is the only angle it reads (arcs come from their end
    // points), so in a file using other angle units, cones are converted.
    let text = if (angle-1.0).abs() > 1.0e-12 {
        let cone = regex::Regex::new(r"(?i)(CONICAL_SURFACE\s*\([^;]*,\s*)([+\-0-9.E]+)(\s*\))").unwrap();
        cone.replace_all(&text,|c: &regex::Captures| format!("{}{:e}{}",&c[1],c[2].parse::<f64>().unwrap_or(0.0)*angle,&c[3])).into_owned()
    } else { text };
    // The parser can't read an empty list. Apps such as Plasticity write them in appearance entries (STYLED_ITEM,
    // DRAUGHTING_MODEL) that the geometry doesn't use, so they become "unset".
    let empty = regex::Regex::new(r"([(,])\s*\(\s*\)\s*([,)])").unwrap();
    let text = empty.replace_all(&text,"${1}$$${2}").into_owned();
    let table = Table::from_step(&text).ok_or("STEP parsing failed.")?;
    // The upstream converter can omit unsupported faces. Detect this before any tessellation.
    for source in table.shell.values() {
        let shell = table.to_compressed_shell(source).map_err(|e|format!("STEP shell: {e:?}"))?;
        if shell.faces.len() != source.cfs_faces.len() { return Err("STEP contains unsupported faces; import would omit geometry.".into()); }
    }
    let assembly = table.step_assy().map_err(|e|format!("STEP assembly: {e:?}"))?;
    let meshed = assembly.map(|node: &ProductEntity| {
        let mut meshes = Vec::new();
        for shape in &node.shape {
            let shells = match shape { ProductShape::Solid(s)=>&s.boundaries, ProductShape::Shells(s)=>s, ProductShape::Matrix(_)=>continue };
            for shell in shells {
                match mesh_shell(shell, STEP_TOLERANCE_MM/scale) {
                    Ok(triangles) => meshes.push(triangles),
                    Err(e) => return NodeEntity { shape: Err(e),attrs: () },
                }
            }
        }
        NodeEntity { shape: Ok(meshes),attrs: () }
    }, |edge: &AssembleEntity| EdgeEntity { matrix: Matrix4::try_from(&edge.matrix).expect("Unsupported STEP assembly placement"),attrs: () });
    let before = output.triangles;
    for top in meshed.top_nodes() {
        for path in meshed.paths_iter(top.index()) {
            let matrix = path.matrix();
            let node = path.terminal_node();
            let meshes = node.shape().as_ref().map_err(|e|e.clone())?;
            for mesh in meshes {
                for face in mesh {
                    let mut points = [[0.0;3];3];
                    for (i, vertex) in face.iter().enumerate() {
                        let p = matrix.transform_point(*vertex);
                        points[i] = [p.x*scale,p.y*scale,p.z*scale];
                    }
                    if matrix.determinant() < 0.0 { points.swap(1,2); }
                    output.triangle(points)?;
                }
            }
        }
    }
    // Some apps (Plasticity, through HOOPS Exchange) attach the solid to the part through a further shape relationship
    // the assembly reader doesn't follow, so it finds nothing. Then every solid in the file is meshed where it is.
    if output.triangles == before {
        for source in table.shell.values() {
            let shell = table.to_compressed_shell(source).map_err(|e|format!("STEP shell: {e:?}"))?;
            for face in mesh_shell(&shell, STEP_TOLERANCE_MM/scale)? {
                let mut points = [[0.0;3];3];
                for (i, p) in face.iter().enumerate() {
                    points[i] = [p.x*scale,p.y*scale,p.z*scale];
                }
                output.triangle(points)?;
            }
        }
    }
    Ok(())
}
fn run() -> Result<()> {
    // Keep parser/tessellator failures isolated from the app, including pathological input.
    unsafe { let cpu = libc::rlimit { rlim_cur: 60,rlim_max: 60 }; libc::setrlimit(libc::RLIMIT_CPU,&cpu); let heap = libc::rlimit { rlim_cur: 2*1024*1024*1024,rlim_max: 2*1024*1024*1024 }; libc::setrlimit(libc::RLIMIT_DATA,&heap); }
    let args: Vec<_> = std::env::args().collect();
    if args.len()!=3 { return Err("Usage: resinroom-import INPUT OUTPUT.stl".into()); }
    if fs::metadata(&args[1]).map_err(|e|e.to_string())?.len() > 256*1024*1024 { return Err("Model files are limited to 256 MB.".into()); }
    let mut output = Output { writer: BufWriter::new(fs::File::create(&args[2]).map_err(|e|e.to_string())?),triangles: 0,weld: None };
    output.writer.write_all(&[0u8;84]).map_err(|e|e.to_string())?;
    let ext = Path::new(&args[1]).extension().and_then(|s|s.to_str()).unwrap_or("").to_lowercase();
    match ext.as_str() { "fbx"=>fbx(&args[1],&mut output)?,"step"|"stp"=>step(&args[1],&mut output)?,_=>return Err("Unsupported model format.".into()) }
    if output.triangles==0 { return Err("No printable mesh geometry was found.".into()); }
    output.writer.seek(SeekFrom::Start(80)).map_err(|e|e.to_string())?;
    output.writer.write_all(&(output.triangles as u32).to_le_bytes()).map_err(|e|e.to_string())?;
    output.writer.flush().map_err(|e|e.to_string())?;
    Ok(())
}
fn main() { if let Err(message) = run() { eprintln!("{message}");std::process::exit(1); } }
