enum ConfidentialMode {
  standard,
  private,
  zk;

  const ConfidentialMode();

  static ConfidentialMode deserialize(String? raw) =>
      values.firstWhere((mode) => mode.name == raw, orElse: () => standard);
}
