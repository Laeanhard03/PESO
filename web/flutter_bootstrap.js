{{flutter_js}}
{{flutter_build_config}}

// Start the app immediately. Flutter's loader would otherwise wait up to 4 s
// for a service worker before downloading the app on first visits.
_flutter.loader.load();

// The image-cache worker is the app's sole root-scope worker. It only caches
// images, so it is registered after the page has loaded, never blocking it.
if ('serviceWorker' in navigator) {
  window.addEventListener('load', function () {
    navigator.serviceWorker
      .register('peso-image-cache-worker.js?v=' + {{flutter_service_worker_version}})
      .catch(function (error) {
        console.warn('PESO image cache worker could not be registered.', error);
      });
  });
}
