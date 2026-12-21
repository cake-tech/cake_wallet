const _ipfsGateway = "https://ipfs.cakelabs.com/ipfs/";
const _ipfsScheme = "ipfs://";

// Links to other IPFS gateways are moved to ours, since public gateways get retired or
// rate-limited. Only rewritten when what follows /ipfs/ (or precedes .ipfs.) looks like a cid (46 characters).
final _pathGatewayUrl = RegExp(
  r"^https://[^/?#]+/ipfs/([a-z0-9]{46,})(?=[/?#]|$)(.*)$",
  caseSensitive: false,
);
final _subdomainGatewayUrl = RegExp(
  r"^https://([a-z0-9]{46,})\.ipfs\.[^/?#]+(.*)$",
  caseSensitive: false,
);

String? tryNormalizeIpfsUrl(String? url) {
  if (url == null) {
    return null;
  }

  final gatewayUrl = _pathGatewayUrl.firstMatch(url) ?? _subdomainGatewayUrl.firstMatch(url);

  if (gatewayUrl != null) {
    return "$_ipfsGateway${gatewayUrl[1]}${gatewayUrl[2]}";
  }

  if (!url.toLowerCase().startsWith(_ipfsScheme)) {
    return url.toLowerCase().startsWith("https://") ? url : null;
  }

  var cid = url.substring(_ipfsScheme.length);

  // Some minters write ipfs://ipfs/<cid>, which would double the gateway path.
  if (cid.toLowerCase().startsWith("ipfs/")) {
    cid = cid.substring(5);
  }

  if (cid.isEmpty) {
    return null;
  }

  return "$_ipfsGateway$cid";
}
