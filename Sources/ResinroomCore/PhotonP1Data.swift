// Anycubic Photon P1 printer profile, taken from a Photon Workshop 4.2.1 export.
// Printer and factory resin data only: the user's own resin copies were removed, and the job-specific
// parts (model name, counts, bounds, cost) are blank. Generated; edit by re-extracting, not by hand.
import Foundation

enum PhotonP1Data {
    static let sceneHeader = "QU5ZQ1VCSUMtUFdTWgAAAEFueWN1YmljUGhvdG9uV29ya3Nob3AgRXhwb3J0cwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADAAAAAwAAAAAAAAAAAAAAAACAPwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=="
    static let softwareInfo = #"""
{
    "mark": "AC-PC",
    "opengl": "3.3-CoreProfile",
    "os": "macos-x64Qt6Cloud4.x",
    "version": "4.2.02026-08-07 19:47:44"
}
"""#
    static let lcdFunction = #"""
{
    "models_processed_info": {
        "models": [
            {
                "auto_support": 0,
                "hollow": 0,
                "makeronline_sourceid": 0,
                "manual_support": 0,
                "name": "",
                "punch": 0,
                "source_from": 0
            }
        ],
        "scene_models_from": 1,
        "slice_paras_process": 0,
        "software_version": "AnycubicPhotonWorkshop_V4.2.1__20260917105715"
    },
    "rerf_function": {
        "enable": false,
        "model_name": "",
        "model_type": 1,
        "partition_exposure_array": [],
        "partition_num": 0
    }
}
"""#
    static let printInfo = #"""
{
    "cost": 0.0,
    "currency": "$",
    "model_layers_count": 0,
    "options_infos": [
        {
            "calced_time": 0.0,
            "enabled": true,
            "name": "dynamicRelease"
        },
        {
            "calced_time": 0.0,
            "enabled": true,
            "name": "offLightCompensation"
        },
        {
            "calced_time": 0.0,
            "enabled": true,
            "name": "platformOffsetComp"
        }
    ],
    "print_time": 0,
    "sub_estimated_infos": [],
    "volume": 1.0,
    "weight": 1.1
}
"""#
    static let resins = #"""
{
    "version": "3",
    "machine_type": {
        "version": "3",
        "name": "Anycubic Photon P1",
        "key_suffix": "pp1",
        "key_image_format": "pwszImg",
        "res_x": 13312,
        "res_y": 5120,
        "xy_pixel": 16.799999237060548,
        "xy_pixel_y": 24.799999237060548,
        "rotate_z": 180.0,
        "max_samples": 16,
        "property": 119,
        "print_xsize": 223.6416015625,
        "print_ysize": 125.97599792480469,
        "print_zsize": 230.0,
        "max_file_version": 518,
        "prev_back_color": [
            0.0078125,
            0.28125,
            0.390625
        ],
        "prev_model_color": [
            0.8046875,
            0.8046875,
            0.8046875
        ],
        "prev_supports_color": [
            0.07421875,
            0.92578125,
            0.9296875
        ],
        "prev_image_size": [
            224,
            168
        ],
        "child_screen": [
            {
                "x": 420,
                "y": 0,
                "width": 3928,
                "height": 5120
            },
            {
                "x": 8966,
                "y": 0,
                "width": 3928,
                "height": 5120
            }
        ],
        "prev2_back_color": [
            0.07842999696731568,
            0.1058799996972084,
            0.16077999770641328
        ],
        "prev2_image_size": [
            336,
            252
        ],
        "raster_segments_capacity": 100000,
        "raster_antialiasing": 4,
        "cloudprev_back_color": [
            0.9333333373069763,
            0.9411764740943909,
            0.9647058844566345
        ],
        "cloudprev_imag_size": [
            800,
            600
        ],
        "print_platform_zheights": [
            0.0,
            35.0
        ],
        "print_exposure_calibration_func": 1
    },
    "machine_extern": {
        "version": "3",
        "alias": "Anycubic Photon P1",
        "picture": "Anycubic_Photon_P1.png",
        "cloud_property": 0,
        "device_cn_code": "",
        "factory_resins": [
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "10",
                    "currency": "$",
                    "price": 220.0,
                    "type": "16K标准树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "16K_standard_resin",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@16K_standard_resin@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 1.600000023841858,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "10",
                    "currency": "$",
                    "price": 220.0,
                    "type": "16K标准树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "16K_standard_resin",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print_orange_red",
                    "name": "Anycubic@16K_standard_resin@NFEP@high_quality_print_orange_red"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 1.600000023841858,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "10",
                    "currency": "$",
                    "price": 220.0,
                    "type": "16K标准树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "16K_standard_resin",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@16K_standard_resin@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 2.5,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "10",
                    "currency": "$",
                    "price": 220.0,
                    "type": "16K标准树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "16K_standard_resin",
                    "film_name": "NFEP",
                    "setting_name": "normal_print_orange_red",
                    "name": "Anycubic@16K_standard_resin@NFEP@normal_print_orange_red"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 2.799999952316284,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "19",
                    "currency": "$",
                    "price": 220.0,
                    "type": "类ABS树脂2.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "abs_like_resin_2.0",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@abs_like_resin_2.0@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 1.399999976158142,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "19",
                    "currency": "$",
                    "price": 220.0,
                    "type": "类ABS树脂2.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "abs_like_resin_2.0",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@abs_like_resin_2.0@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 2.0,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "19",
                    "currency": "$",
                    "price": 220.0,
                    "type": "类ABS树脂3.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "abs_like_resin_3.0",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@abs_like_resin_3.0@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 1.399999976158142,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "19",
                    "currency": "$",
                    "price": 220.0,
                    "type": "类ABS树脂3.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "abs_like_resin_3.0",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@abs_like_resin_3.0@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 2.0,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "19",
                    "currency": "$",
                    "price": 220.0,
                    "type": "类ABS树脂 Pro 2",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "abs_like_resin_pro2",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@abs_like_resin_pro2@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 1.399999976158142,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "19",
                    "currency": "$",
                    "price": 220.0,
                    "type": "类ABS树脂 Pro 2",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "abs_like_resin_pro2",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@abs_like_resin_pro2@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 2.0,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "19",
                    "currency": "$",
                    "price": 220.0,
                    "type": "类ABS树脂 V2",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "abs_like_resin_v2",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@abs_like_resin_v2@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 1.399999976158142,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "19",
                    "currency": "$",
                    "price": 220.0,
                    "type": "类ABS树脂 V2",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "abs_like_resin_v2",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@abs_like_resin_v2@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 2.0,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "18",
                    "currency": "$",
                    "price": 220.0,
                    "type": "生物相容树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "bio_resin",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@bio_resin@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 1.5,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "18",
                    "currency": "$",
                    "price": 220.0,
                    "type": "生物相容树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "bio_resin",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@bio_resin@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 1.7999999523162842,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "25",
                    "currency": "$",
                    "price": 220.0,
                    "type": "BJD耐磨树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "bjd_wear_resistant_resin",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@bjd_wear_resistant_resin@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 2.4000000953674318,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "24",
                    "currency": "$",
                    "price": 220.0,
                    "type": "DIY 调色树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "diy_color_mixing_resin",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@diy_color_mixing_resin@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [],
                    "material_scale_coeffs_mode": 0,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 1.5,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "24",
                    "currency": "$",
                    "price": 220.0,
                    "type": "DIY 调色树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "diy_color_mixing_resin",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@diy_color_mixing_resin@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [],
                    "material_scale_coeffs_mode": 0,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 1.7999999523162842,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "16",
                    "currency": "$",
                    "price": 220.0,
                    "type": "DLP红蜡树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "dlp_craftsman_resin",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@dlp_craftsman_resin@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 35.0,
                    "bott_time_dual": 30.0,
                    "exposure_time": 1.600000023841858,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "16",
                    "currency": "$",
                    "price": 220.0,
                    "type": "DLP红蜡树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "dlp_craftsman_resin",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@dlp_craftsman_resin@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 35.0,
                    "bott_time_dual": 30.0,
                    "exposure_time": 2.0999999046325685,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "23",
                    "currency": "$",
                    "price": 220.0,
                    "type": "高透树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "high_clear_resin",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@high_clear_resin@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": -1,
                    "temperature_coefficients": []
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.00600004196167
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 30.0,
                    "bott_time_dual": 25.0,
                    "exposure_time": 3.9000000953674318,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "23",
                    "currency": "$",
                    "price": 220.0,
                    "type": "高透树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "high_clear_resin",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@high_clear_resin@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": -1,
                    "temperature_coefficients": []
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.00600004196167
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 30.0,
                    "bott_time_dual": 25.0,
                    "exposure_time": 4.400000095367432,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "22",
                    "currency": "$",
                    "price": 220.0,
                    "type": "高速树脂 2.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "high_speed_resin_2.0",
                    "film_name": "NFEP",
                    "setting_name": "fast_print",
                    "name": "Anycubic@high_speed_resin_2.0@NFEP@fast_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 15.0,
                    "bott_time_dual": 10.0,
                    "exposure_time": 1.5,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.10000000149011612,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "22",
                    "currency": "$",
                    "price": 220.0,
                    "type": "高速树脂 2.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "high_speed_resin_2.0",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@high_speed_resin_2.0@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 15.0,
                    "bott_time_dual": 10.0,
                    "exposure_time": 1.100000023841858,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "12",
                    "currency": "$",
                    "price": 220.0,
                    "type": "植物基树脂 2.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "plant_based_resin_2.0",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@plant_based_resin_2.0@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0069999694824219
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.00600004196167
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.003000020980835
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 1.5,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "12",
                    "currency": "$",
                    "price": 220.0,
                    "type": "植物基树脂 2.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "plant_based_resin_2.0",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@plant_based_resin_2.0@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0069999694824219
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.00600004196167
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.003000020980835
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 2.0,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "10",
                    "currency": "$",
                    "price": 220.0,
                    "type": "标准树脂_正常",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "standard_resin",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@standard_resin@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 1.5,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "10",
                    "currency": "$",
                    "price": 220.0,
                    "type": "标准树脂_正常",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "standard_resin",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@standard_resin@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 2.0,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "10",
                    "currency": "$",
                    "price": 220.0,
                    "type": "标准树脂+",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "standard_resin+",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@standard_resin+@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 1.5,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "10",
                    "currency": "$",
                    "price": 220.0,
                    "type": "标准树脂+",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "standard_resin+",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@standard_resin+@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 2.0,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "10",
                    "currency": "$",
                    "price": 220.0,
                    "type": "标准树脂 V2",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "standard_resin_v2",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@standard_resin_v2@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 1.5,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "10",
                    "currency": "$",
                    "price": 220.0,
                    "type": "标准树脂 V2",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "standard_resin_v2",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@standard_resin_v2@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 2.0,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "21",
                    "currency": "$",
                    "price": 220.0,
                    "type": "质感树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "texture_resin",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@texture_resin@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 1.5,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "21",
                    "currency": "$",
                    "price": 220.0,
                    "type": "质感树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "texture_resin",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@texture_resin@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0049999952316285
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 25.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 2.0,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "15",
                    "currency": "$",
                    "price": 220.0,
                    "type": "韧性树脂 2.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "tough_resin_2.0",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@tough_resin_2.0@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 2.0,
                            "height": 6.0,
                            "up_speed": 2.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 6.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 6.0,
                            "height": 5.0,
                            "up_speed": 6.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.0019999742507935
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0010000467300416
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 15.0,
                    "bott_time_dual": 10.0,
                    "exposure_time": 1.600000023841858,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "15",
                    "currency": "$",
                    "price": 220.0,
                    "type": "韧性树脂 2.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "tough_resin_2.0",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@tough_resin_2.0@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 2.0,
                            "height": 6.0,
                            "up_speed": 2.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 6.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 6.0,
                            "height": 5.0,
                            "up_speed": 6.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.0019999742507935
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0010000467300416
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 15.0,
                    "bott_time_dual": 10.0,
                    "exposure_time": 2.0999999046325685,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "15",
                    "currency": "$",
                    "price": 220.0,
                    "type": "超韧树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "tough_resin_ultra",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@tough_resin_ultra@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 2.0,
                            "height": 6.0,
                            "up_speed": 2.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 6.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 6.0,
                            "height": 5.0,
                            "up_speed": 6.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.0
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.0010000467300416
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 1.600000023841858,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "15",
                    "currency": "$",
                    "price": 220.0,
                    "type": "超韧树脂",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "tough_resin_ultra",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@tough_resin_ultra@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 2.0,
                            "height": 6.0,
                            "up_speed": 2.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 6.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 6.0,
                            "height": 5.0,
                            "up_speed": 6.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.0
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.0
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.0010000467300416
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 15.0,
                    "exposure_time": 2.0999999046325685,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "17",
                    "currency": "$",
                    "price": 220.0,
                    "type": "水洗类ABS树脂3.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "water_wash_abs-like_Resin_3.0",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@water_wash_abs-like_Resin_3.0@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.00600004196167
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 20.0,
                    "bott_time_dual": 20.0,
                    "exposure_time": 2.299999952316284,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "17",
                    "currency": "$",
                    "price": 220.0,
                    "type": "水洗树脂 +",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "water_wash_resin+",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@water_wash_resin+@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.00600004196167
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 30.0,
                    "bott_time_dual": 25.0,
                    "exposure_time": 1.5,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "17",
                    "currency": "$",
                    "price": 220.0,
                    "type": "水洗树脂 +",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "water_wash_resin+",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@water_wash_resin+@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.00600004196167
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 30.0,
                    "bott_time_dual": 25.0,
                    "exposure_time": 2.0,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "17",
                    "currency": "$",
                    "price": 220.0,
                    "type": "水洗树脂2.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "water_wash_resin_2.0",
                    "film_name": "NFEP",
                    "setting_name": "high_quality_print",
                    "name": "Anycubic@water_wash_resin_2.0@NFEP@high_quality_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.00600004196167
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 30.0,
                    "bott_time_dual": 25.0,
                    "exposure_time": 1.5,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.029999999329447748,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            },
            {
                "version": "2",
                "property": {
                    "version": "4",
                    "code": "17",
                    "currency": "$",
                    "price": 220.0,
                    "type": "水洗树脂2.0",
                    "volume": 1000.0,
                    "subfunc_code": 0,
                    "density": 1.2000000476837159,
                    "target_temperature": 25.0,
                    "brand_name": "Anycubic",
                    "resin_name": "water_wash_resin_2.0",
                    "film_name": "NFEP",
                    "setting_name": "normal_print",
                    "name": "Anycubic@water_wash_resin_2.0@NFEP@normal_print"
                },
                "depth_penetration_curve": {
                    "zthick_min": 0.009999999776482582,
                    "zthick_max": 0.20000000298023225,
                    "light_intensity": 9000.0,
                    "safety_coefficient": 1.600000023841858,
                    "current_tempcurve_selector": 0,
                    "temperature_coefficients": [
                        {
                            "temperature": 25.0,
                            "x_coefficient": 197.77999877929688,
                            "y_compensation": 1803.199951171875
                        },
                        {
                            "temperature": 10.0,
                            "x_coefficient": 184.27000427246095,
                            "y_compensation": 1675.800048828125
                        },
                        {
                            "temperature": 55.0,
                            "x_coefficient": 166.75999450683595,
                            "y_compensation": 1474.0999755859376
                        },
                        {
                            "temperature": 35.0,
                            "x_coefficient": 161.19000244140626,
                            "y_compensation": 1417.300048828125
                        },
                        {
                            "temperature": 45.0,
                            "x_coefficient": 167.30999755859376,
                            "y_compensation": 1480.9000244140626
                        }
                    ]
                },
                "slice_extpara": {
                    "version": "3",
                    "multi_state_used": 1,
                    "transition_layercount": 15,
                    "transition_type": 0,
                    "multi_state_paras": {
                        "bott_0": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "bott_1": {
                            "down_speed": 3.0,
                            "height": 5.0,
                            "up_speed": 3.0
                        },
                        "normal_0": {
                            "down_speed": 3.0,
                            "height": 4.0,
                            "up_speed": 3.0
                        },
                        "normal_1": {
                            "down_speed": 8.0,
                            "height": 5.0,
                            "up_speed": 8.0
                        }
                    },
                    "exposure_compensate": 0.0,
                    "intelli_mode": 1,
                    "max_acceleration": 2.0,
                    "separate_support_exposure_delayed": 0.0,
                    "material_scale_coeffs": [
                        {
                            "mesh_box_size_start": 0.0,
                            "mesh_box_size_end": 60.0,
                            "compensate_scale": 1.00600004196167
                        },
                        {
                            "mesh_box_size_start": 60.0,
                            "mesh_box_size_end": 90.0,
                            "compensate_scale": 1.003999948501587
                        },
                        {
                            "mesh_box_size_start": 90.0,
                            "mesh_box_size_end": 130.0,
                            "compensate_scale": 1.003000020980835
                        },
                        {
                            "mesh_box_size_start": 130.0,
                            "mesh_box_size_end": 200.0,
                            "compensate_scale": 1.0019999742507935
                        }
                    ],
                    "material_scale_coeffs_mode": 1,
                    "material_scale_xyz": {
                        "x": 1.0,
                        "y": 1.0,
                        "z": 1.0
                    }
                },
                "slicepara": {
                    "anti_count": 16,
                    "blur_level": 0,
                    "bott_layers": 1,
                    "bott_time": 30.0,
                    "bott_time_dual": 25.0,
                    "exposure_time": 2.0,
                    "gray_level": 0,
                    "off_time": 2.0,
                    "use_indivi_layerpara": 0,
                    "use_random_erode": 0,
                    "zdown_speed": 6.0,
                    "zthick": 0.05000000074505806,
                    "zup_height": 9.0,
                    "zup_speed": 6.0,
                    "wait_before_lift": 0.0,
                    "wait_after_lift": 0.0,
                    "bott_off_time": 30.0,
                    "bott_wait_before_lift": 0.0,
                    "bott_wait_after_lift": 0.0
                }
            }
        ],
        "user_resins": [
        ],
        "active_resins": [
            "Anycubic@abs_like_resin_2.0@NFEP@normal_print"
        ],
        "firmware_calc_print_time": 1,
        "firmware_calc_print_time_paras": {
            "version": "2",
            "MACHINE_AXIS_STEPS_PER_UNIT": [
                100.0,
                100.0,
                3200.0,
                94.0
            ],
            "MACHINE_BLOCK_BUFFER_SIZE": 32,
            "MACHINE_DEFAULT_ACCELERATION": 1000.0,
            "MACHINE_DEFAULT_MINSEGMENTTIME": 20000,
            "MACHINE_DEFAULT_XYJERK": 20.0,
            "MACHINE_DEFAULT_ZJERK": 0.20000000298023225,
            "MACHINE_GENERATE_FRAME_TIME": 450.0,
            "MACHINE_MAX_ACCELERATION": [
                1000,
                1000,
                160,
                1000
            ],
            "MACHINE_MAX_FEEDRATE": [
                200.0,
                200.0,
                20.0,
                45.0
            ],
            "MACHINE_MAX_STEP_FREQUENCY": 256000,
            "MACHINE_MINIMUM_PLANNER_SPEED": 0.05000000074505806,
            "MACHINE_NOR_LAYER_DOWN_HEIGHT_DIV": 0.25,
            "MACHINE_NOR_LAYER_DOWN_SPEED_DIV": 0.5,
            "MACHINE_NOR_LAYER_UP_HEIGHT_DIV": 0.25,
            "MACHINE_NOR_LAYER_UP_SPEED_DIV": 0.5,
            "MACHINE_STEP_MUL": 1,
            "MACHINE_TIME_COMPENSATE": 0.0,
            "MACHINE_TIM_PRES": 30.0,
            "MACHINE_TIM_RCC_CLK": 60.0,
            "FUNCTION": 1,
            "MACHINE_MODE_ACCELERATION": [
                0,
                0,
                0,
                0
            ],
            "LAYER_COMPENSATE": [
                0,
                0,
                0,
                0
            ],
            "HEIGHT_COMPENSATE": [
                0,
                0,
                0,
                0
            ],
            "TIMES_COMPENSATE": [
                0,
                0,
                0,
                0
            ]
        },
        "firmware_calc_exp_time_paras": {
            "precision_range_branch": [
                0.0,
                5.0,
                25.0
            ],
            "precision_per_volume": 5.0,
            "precision_coeff_value": [
                0.024000000208616258,
                0.009999999776482582,
                -0.20000000298023225
            ],
            "energy_coeff": 0.0,
            "machine_exposure_ton": 0.4000000059604645
        }
    }
}
"""#
}
