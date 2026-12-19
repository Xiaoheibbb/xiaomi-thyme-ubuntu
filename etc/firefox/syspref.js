// Thyme: force hardware WebRender/WebGL on Adreno 650 (freedreno/Turnip)
pref("gfx.webrender.all", true);
pref("gfx.webrender.software", false);
pref("layers.acceleration.force-enabled", true);
pref("webgl.force-enabled", true);
pref("media.hardware-video-decoding.force-enabled", true);
