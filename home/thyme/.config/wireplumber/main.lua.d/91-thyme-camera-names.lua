-- Camera node names/priorities for WirePlumber 0.4.x (Ubuntu 24.04).
-- Records 91-thyme-camera-names.conf used the WirePlumber 0.5 config format.
libcamera_monitor.rules = {
  {
    matches = { { { "node.name", "matches", "libcamera_input._base_soc_0_cci_ac4f000_i2c-bus_1_camera_3d" } } },
    apply_properties = {
      ["node.description"] = "Xiaomi Mi 10S Main (S5KHMX)",
      ["priority.session"] = 1000,
    },
  },
  {
    matches = { { { "node.name", "matches", "libcamera_input._base_soc_0_cci_ac50000_i2c-bus_1_camera_36" } } },
    apply_properties = {
      ["node.description"] = "Xiaomi Mi 10S Ultrawide (OV13B10)",
      ["priority.session"] = 750,
    },
  },
  {
    matches = { { { "node.name", "matches", "libcamera_input._base_soc_0_cci_ac50000_i2c-bus_0_camera_10" } } },
    apply_properties = {
      ["node.description"] = "Xiaomi Mi 10S Front (S5K3T2)",
      ["priority.session"] = 700,
    },
  },
}
