import 'package:injectable/injectable.dart';

import '../../core/network/api_client.dart';
import '../../core/network/api_config.dart';

/// Called by the generated GetIt disposal registration only when instantiated.
void disposeApiClient(ApiClient client) => client.close();

/// Register only the typed network boundary, not raw Dio or a transport for
/// operational mutations. ApiConfig is registered explicitly at startup.
@module
abstract class NetworkModule {
  @LazySingleton(dispose: disposeApiClient)
  ApiClient apiClient(ApiConfig config) => ApiClient(config: config);
}
