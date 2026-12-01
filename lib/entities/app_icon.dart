import "package:cake_wallet/wallet_type_utils.dart";

enum AppIcon {
  cakeWallet("Cake Wallet", "cake_wallet", null),
  moneroCom("Monero.com", "monero_com", "AppIconMoneroCom"),
  cakeLabs("Cake Labs", "cake_labs", "AppIconCakeLabs"),
  cakeOg("Cake OG", "cake_og", "AppIconCakeOG"),
  betaTester("Beta Tester", "beta_tester", "AppIconBetaTester"),
  cakeEu("Cake EU", "cake_eu", "AppIconCakeEU"),
  cakeUs("Cake US", "cake_us", "AppIconCakeUS"),
  retro("Retro", "retro", "AppIconRetro"),
  bitcoin("Bitcoin", "bitcoin", "AppIconBitcoin"),
  monero("Monero", "monero", "AppIconMonero"),
  moneroOg("Monero OG", "monero_og", "AppIconMoneroOG"),
  monoNero("Mono-nero", "mono_nero", "AppIconMonoNero");

  const AppIcon(this.title, this._assetName, this._nativeName);

  final String title;
  final String _assetName;

  // iOS icon set and Android launcher alias
  final String? _nativeName;

  static const _moneroOnlyIcons = [moneroCom, cakeOg, monero, moneroOg, monoNero];

  static List<AppIcon> get available => isMoneroOnly ? _moneroOnlyIcons : values;

  static AppIcon get _defaultIcon => isMoneroOnly ? moneroCom : cakeWallet;

  String get iconPath => "assets/new-ui/app_icons/$_assetName.svg";

  String? get nativeName => this == _defaultIcon ? null : _nativeName;

  // All icons, as the active one may not be offered by this flavor
  static AppIcon? fromNativeName(String? name) =>
      name == null ? _defaultIcon : values.where((icon) => icon._nativeName == name).firstOrNull;
}
