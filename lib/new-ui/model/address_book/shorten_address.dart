const _defaultHead = 12;
const _defaultTail = 8;

String shortenAddress(String address, {int head = _defaultHead, int tail = _defaultTail}) =>
    address.length <= head + tail + 1
    ? address
    : "${address.substring(0, head)}…${address.substring(address.length - tail)}";
