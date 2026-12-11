// CloudFront Function (cloudfront-js-2.0), viewer request, default behaviour of the admin web only.
// The admin web is a single-page app: a path whose last segment has no file extension (/users/123) is a route of the
// app, so serve index.html and let the router show the page. Files (/assets/index-abc.js, /favicon.ico) pass through.
function handler(event) {
  var request = event.request;
  var uri = request.uri;
  var lastSegment = uri.substring(uri.lastIndexOf('/') + 1);
  if (lastSegment.indexOf('.') === -1) {
    request.uri = '/index.html';
  }
  return request;
}
