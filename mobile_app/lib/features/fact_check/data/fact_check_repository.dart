import 'package:dio/dio.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';
import '../../../models/fact_check_report_model.dart';

class FactCheckRepository {
  FactCheckRepository(this._dio);

  final Dio _dio;

  Future<FactCheckReportModel> checkText(String text) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ApiConstants.factCheckText,
        data: {'text': text.trim(), 'language_code': 'en'},
      );
      final data = response.data;
      if (data == null) {
        throw Exception('The fact-check service returned an empty response.');
      }
      return FactCheckReportModel.fromJson(data);
    } on DioException catch (error) {
      throw Exception(DioClient.parseError(error));
    }
  }

  Future<List<FactCheckReportModel>> getReports() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ApiConstants.factCheckReports,
        queryParameters: const {'limit': 20, 'offset': 0},
      );
      final items = response.data?['items'];
      if (items is! List) return [];
      return items
          .whereType<Map>()
          .map((item) => FactCheckReportModel.fromJson(
                Map<String, dynamic>.from(item),
              ))
          .toList();
    } on DioException catch (error) {
      throw Exception(DioClient.parseError(error));
    }
  }

  Future<FactCheckReportModel> getReport(String id) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ApiConstants.factCheckReport(id),
      );
      final data = response.data;
      if (data == null) {
        throw Exception('The fact-check report could not be loaded.');
      }
      return FactCheckReportModel.fromJson(data);
    } on DioException catch (error) {
      throw Exception(DioClient.parseError(error));
    }
  }

  Future<void> deleteReport(String id) async {
    try {
      await _dio.delete<void>(ApiConstants.factCheckReport(id));
    } on DioException catch (error) {
      throw Exception(DioClient.parseError(error));
    }
  }
}
