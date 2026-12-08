// CloudFront viewer-request function: lets through only viewers inside allowed_cidrs (IPv4).
// Terraform fills in the list (modules/edge/main.tf).
var CIDRS = ${cidrs};

function ip4(text) {
  var p = text.split('.');
  return (((+p[0]) << 24) >>> 0) + ((+p[1]) << 16) + ((+p[2]) << 8) + (+p[3]);
}

function inside(address, cidr) {
  var parts = cidr.split('/');
  var bits = +parts[1];
  var mask = bits === 0 ? 0 : (0xffffffff << (32 - bits)) >>> 0;
  return ((address & mask) >>> 0) === ((ip4(parts[0]) & mask) >>> 0);
}

function handler(event) {
  var ip = event.viewer.ip;
  if (ip.indexOf(':') < 0) {
    var address = ip4(ip);
    for (var i = 0; i < CIDRS.length; i++) {
      if (inside(address, CIDRS[i])) {
        return event.request;
      }
    }
  }
  return { statusCode: 403, statusDescription: 'Forbidden' };
}
