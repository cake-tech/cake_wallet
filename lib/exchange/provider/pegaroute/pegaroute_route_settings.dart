import "package:cake_wallet/entities/confidential_mode.dart";

extension PegarouteConfidentialMode on ConfidentialMode {
  String? get queryValue => switch (this) {
    ConfidentialMode.standard => null,
    ConfidentialMode.private => "true",
    ConfidentialMode.zk => "zk",
  };
}

const pegarouteRouteProviders = ["instaswap", "thorchain", "maya", "squid", "openocean"];

const pegarouteCexRouteProviders = ["swapspace"];

const pegarouteAllRouteProviders = [
  ...pegarouteRouteProviders,
  ...pegarouteCexRouteProviders,
];

const pegarouteProviderLabels = <String, String>{
  "instaswap": "Instaswap",
  "thorchain": "THORChain",
  "maya": "Maya",
  "squid": "Squid",
  "openocean": "OpenOcean",
};

const pegarouteCexProviderLabels = <String, String>{
  "swapspace": "SwapSpace",
};
