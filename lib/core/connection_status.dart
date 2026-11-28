/// 长连接状态及核心安排的下一次重试时间。
typedef ConnectionStatus = ({String state, int? retryAtMs});

ConnectionStatus readConnectionStatus(Map<String, dynamic> event) =>
    (state: event['state'] as String, retryAtMs: event['retryAtMs'] as int?);
