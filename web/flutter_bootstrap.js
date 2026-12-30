{{flutter_js}}
{{flutter_build_config}}

// Serve the rendering engine from this site rather than Google's CDN, so the
// installed app can start offline.
_flutter.loader.load({
  config: { canvasKitBaseUrl: 'canvaskit/' },
});
