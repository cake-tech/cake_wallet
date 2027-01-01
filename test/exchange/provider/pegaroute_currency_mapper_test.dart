import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_api_schema.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_currency_mapper.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/spl_token.dart";
import "package:cw_core/tron_token.dart";
import "package:flutter_test/flutter_test.dart";

const _mapper = PegarouteCurrencyMapper();

const _chains = [
  PegarouteChain(id: "BTC", name: "Bitcoin"),
  PegarouteChain(id: "ETH", name: "Ethereum", chainId: 1),
  PegarouteChain(id: "BSC", name: "BNB Smart Chain", chainId: 56),
  PegarouteChain(id: "BASE", name: "Base", chainId: 8453),
  PegarouteChain(id: "ARBITRUM", name: "Arbitrum", chainId: 42161),
  PegarouteChain(id: "POLYGON", name: "Polygon", chainId: 137),
  PegarouteChain(id: "SOL", name: "Solana"),
  PegarouteChain(id: "TRON", name: "Tron"),
  PegarouteChain(id: "XMR", name: "Monero"),
  PegarouteChain(id: "ZEC", name: "Zcash"),
];

const _usdtEth = "USDT-0xdac17f958d2ee523a2206206994597c13d831ec7";
const _usdcSol = "USDC-EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v";
const _usdtTron = "USDT-TR7NHQJEKQXGTCI8Q8ZY4PL8OTSZGJLJ6T";

const _ethTokens = [
  PegarouteToken(id: "ETH", symbol: "ETH"),
  PegarouteToken(id: _usdtEth, symbol: "USDT"),
];
const _solTokens = [
  PegarouteToken(id: "SOL", symbol: "SOL"),
  PegarouteToken(id: _usdcSol, symbol: "USDC"),
];
const _tronTokens = [
  PegarouteToken(id: "TRX", symbol: "TRX"),
  PegarouteToken(id: _usdtTron, symbol: "USDT"),
];

void main() {
  test("maps native coins by chain and title", () {
    expect(
      _mapper
          .assetFor(
            CryptoCurrency.btc,
            chains: _chains,
            tokens: const [PegarouteToken(id: "BTC", symbol: "BTC")],
          )
          ?.token,
      "BTC",
    );
    expect(_mapper.assetFor(CryptoCurrency.eth, chains: _chains, tokens: _ethTokens)?.token, "ETH");
    expect(
      _mapper.assetFor(CryptoCurrency.baseEth, chains: _chains, tokens: _ethTokens)?.chain,
      "BASE",
    );
    expect(
      _mapper
          .assetFor(
            CryptoCurrency.bnb,
            chains: _chains,
            tokens: const [PegarouteToken(id: "BNB", symbol: "BNB")],
          )
          ?.chain,
      "BSC",
    );
  });

  test("maps an EVM token by contract suffix, ignoring case", () {
    final token = Erc20Token(
      name: "Tether USD",
      symbol: "USDT",
      contractAddress: "0xdAC17F958D2ee523a2206206994597C13D831ec7",
      decimal: 6,
      tag: "ETH",
    );

    final asset = _mapper.assetFor(token, chains: _chains, tokens: _ethTokens);

    expect(asset?.chain, "ETH");
    expect(asset?.token, _usdtEth);
    expect(asset?.isNative, isFalse);
  });

  test("maps an SPL token by mint suffix", () {
    final token = SPLToken(
      name: "USD Coin",
      symbol: "USDC",
      mintAddress: "EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v",
      decimal: 6,
      mint: "EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v",
    );

    final asset = _mapper.assetFor(token, chains: _chains, tokens: _solTokens);

    expect(asset?.chain, "SOL");
    expect(asset?.token, _usdcSol);
  });

  test("maps a TRON token by contract, ignoring the catalog's upper case", () {
    final token = TronToken(
      name: "Tether USD",
      symbol: "USDT",
      contractAddress: "TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t",
      decimal: 6,
    );

    final asset = _mapper.assetFor(token, chains: _chains, tokens: _tronTokens);

    expect(asset?.chain, "TRON");
    expect(asset?.token, _usdtTron);
  });

  test("never matches a token by symbol alone", () {
    const token = CryptoCurrency(title: "USDT", tag: "ETH", name: "fake", decimals: 6);
    final tokens = [
      const PegarouteToken(id: "ETH", symbol: "ETH"),
      const PegarouteToken(id: "USDT-0x1111111111111111111111111111111111111111", symbol: "USDT"),
    ];

    expect(_mapper.assetFor(token, chains: _chains, tokens: tokens), isNull);
  });

  test("chainKeyFor maps currencies without a catalog", () {
    final baseToken = Erc20Token(
      name: "USD Coin",
      symbol: "USDC",
      contractAddress: "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
      decimal: 6,
      tag: "BASE",
      chainId: 8453,
    );
    final baseTokenByChainId = Erc20Token(
      name: "USD Coin",
      symbol: "USDC",
      contractAddress: "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
      decimal: 6,
      chainId: 8453,
    );
    final solToken = SPLToken(
      name: "USD Coin",
      symbol: "USDC",
      mintAddress: "EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v",
      decimal: 6,
      mint: "EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v",
    );
    final tronToken = TronToken(
      name: "Tether USD",
      symbol: "USDT",
      contractAddress: "TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t",
      decimal: 6,
    );

    expect(_mapper.chainKeyFor(CryptoCurrency.eth), "ETH");
    expect(_mapper.chainKeyFor(baseToken), "BASE");
    expect(_mapper.chainKeyFor(baseTokenByChainId), "BASE");
    expect(_mapper.chainKeyFor(solToken), "SOL");
    expect(_mapper.chainKeyFor(tronToken), "TRON");
    expect(_mapper.chainKeyFor(CryptoCurrency.btc), "BTC");
    expect(_mapper.chainKeyFor(CryptoCurrency.zec), "ZEC");
  });

  test("unsupported wallets have no Pegaroute chain", () {
    for (final currency in [
      CryptoCurrency.nano,
      CryptoCurrency.banano,
      CryptoCurrency.wow,
      CryptoCurrency.zano,
      CryptoCurrency.dcr,
    ]) {
      expect(_mapper.chainIdFor(currency, _chains), isNull, reason: currency.title);
    }
  });
}
