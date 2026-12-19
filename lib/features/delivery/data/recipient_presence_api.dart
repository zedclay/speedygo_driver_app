import 'package:dio/dio.dart';
import 'package:speedygo_driver_app/core/constants/app_constants.dart';
import 'package:speedygo_driver_app/core/network/api_error_parser.dart';
import 'package:speedygo_driver_app/features/delivery/data/recipient_presence_models.dart';

abstract class RecipientPresenceClient {
  Future<DriverRecipientPresence?> getCurrent();
}

class RecipientPresenceApi implements RecipientPresenceClient {
  RecipientPresenceApi({required Dio dio}) : _dio = dio;

  final Dio _dio;

  @override
  Future<DriverRecipientPresence?> getCurrent() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ApiEndpoints.currentRecipientPresencePath,
      );
      final data = response.data;
      if (data == null) {
        return null;
      }
      return DriverRecipientPresence.fromJson(data);
    } catch (error) {
      throw mapDioError(error);
    }
  }
}
