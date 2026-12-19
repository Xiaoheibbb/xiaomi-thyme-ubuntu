-- Force the plain ALSA monitor for the SM8250 sound card, and open the speaker
-- sink as 2ch S16LE/48k like stock Android (TERT_MI2S_RX Channels=Two,
-- S16_LE). PipeWire otherwise opens hw:0,0 as 8ch S24_LE, which is
-- significantly quieter through Q6AFE -> CS35L41 than the 2ch S16 path.
alsa_monitor.rules = {
  {
    matches = {
      { { "device.name", "matches", "alsa_card.*" } },
    },
    apply_properties = {
      ["api.alsa.use-acp"] = false,
    },
  },
  {
    matches = {
      { { "node.name", "matches", "alsa_output.*" } },
    },
    apply_properties = {
      ["audio.channels"] = 2,
      ["audio.format"] = "S16LE",
      ["audio.rate"] = 48000,
      ["audio.position"] = "FL,FR",
    },
  },
}
