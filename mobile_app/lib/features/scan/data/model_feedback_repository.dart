import 'package:dio/dio.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';

class PhotoFeedbackStatus {
  const PhotoFeedbackStatus({
    required this.submitted,
    required this.imageRetained,
    this.aiGenerationLabel,
    this.faceManipulationLabel,
    this.reviewStatus,
  });

  final bool submitted;
  final bool imageRetained;
  final String? aiGenerationLabel;
  final String? faceManipulationLabel;
  final String? reviewStatus;

  factory PhotoFeedbackStatus.fromJson(Map<String, dynamic> json) =>
      PhotoFeedbackStatus(
        submitted: json['submitted'] as bool? ?? false,
        imageRetained: json['image_retained'] as bool? ?? false,
        aiGenerationLabel: json['ai_generation_label'] as String?,
        faceManipulationLabel: json['face_manipulation_label'] as String?,
        reviewStatus: json['review_status'] as String?,
      );
}

class ModelFeedbackRepository {
  ModelFeedbackRepository(this._dio);

  final Dio _dio;

  Future<PhotoFeedbackStatus> getPhotoFeedback(String analysisId) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ApiConstants.analysisFeedback(analysisId),
      );
      return PhotoFeedbackStatus.fromJson(response.data ?? const {});
    } on DioException catch (error) {
      throw Exception(DioClient.parseError(error));
    }
  }

  Future<PhotoFeedbackStatus> submitPhotoFeedback({
    required String analysisId,
    required String aiGenerationLabel,
    required String faceManipulationLabel,
    required bool includePhotoForTraining,
    String? imagePath,
  }) async {
    try {
      final form = FormData.fromMap({
        'ai_generation_label': aiGenerationLabel,
        'face_manipulation_label': faceManipulationLabel,
        'include_photo_for_training': includePhotoForTraining,
        if (includePhotoForTraining && imagePath != null)
          'image': await MultipartFile.fromFile(imagePath),
      });
      final response = await _dio.post<Map<String, dynamic>>(
        ApiConstants.analysisFeedback(analysisId),
        data: form,
        options: Options(contentType: Headers.multipartFormDataContentType),
      );
      return PhotoFeedbackStatus.fromJson(response.data ?? const {});
    } on DioException catch (error) {
      throw Exception(DioClient.parseError(error));
    }
  }

  Future<void> deletePhotoFeedback(String analysisId) async {
    try {
      await _dio.delete<Map<String, dynamic>>(
        ApiConstants.analysisFeedback(analysisId),
      );
    } on DioException catch (error) {
      throw Exception(DioClient.parseError(error));
    }
  }
}
