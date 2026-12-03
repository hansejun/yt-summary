import 'dart:io';

import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../error/failure.dart';

/// 입력된 서버 주소를 정규화한다. (스킴 보정, 끝 슬래시 제거)
String normalizeBaseUrl(String raw) {
  var url = raw.trim();
  if (url.isEmpty) return AppConfig.defaultBaseUrl;
  if (!url.contains('://')) url = 'http://$url';
  while (url.endsWith('/')) {
    url = url.substring(0, url.length - 1);
  }
  return url;
}

/// 서버 주소와 Bearer 토큰으로 설정된 dio 인스턴스를 만든다.
Dio buildDio({required String baseUrl, String token = ''}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: normalizeBaseUrl(baseUrl),
      connectTimeout: AppConfig.connectTimeout,
      receiveTimeout: AppConfig.receiveTimeout,
      sendTimeout: AppConfig.receiveTimeout,
      contentType: 'application/json; charset=utf-8',
      responseType: ResponseType.json,
      headers: {
        if (token.trim().isNotEmpty) 'Authorization': 'Bearer ${token.trim()}',
      },
    ),
  );
  return dio;
}

/// [DioException] → [Failure] 변환. docs/api.md의 오류 응답 형식을 따른다.
Failure mapDioException(DioException e) {
  switch (e.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
    case DioExceptionType.connectionError:
      return const ConnectionFailure();
    case DioExceptionType.badResponse:
      final status = e.response?.statusCode ?? 500;
      final message = _extractMessage(e.response?.data);
      switch (status) {
        case 401:
          return message == null
              ? const UnauthorizedFailure()
              : UnauthorizedFailure(message);
        case 404:
          return message == null
              ? const NotFoundFailure()
              : NotFoundFailure(message);
        case 409:
          return message == null
              ? const ConflictFailure()
              : ConflictFailure(message);
        case 422:
          return message == null
              ? const InvalidRequestFailure()
              : InvalidRequestFailure(message);
        default:
          return message == null
              ? const ServerFailure()
              : ServerFailure(message);
      }
    case DioExceptionType.cancel:
      return const UnknownFailure('요청이 취소되었습니다.');
    case DioExceptionType.badCertificate:
      return const ConnectionFailure();
    case DioExceptionType.unknown:
      if (e.error is SocketException || e.error is HttpException) {
        return const ConnectionFailure();
      }
      if (e.error is FormatException) {
        return const ServerFailure('서버 응답을 해석할 수 없습니다.');
      }
      return const ConnectionFailure();
  }
}

String? _extractMessage(Object? data) {
  if (data is Map && data['error'] is Map) {
    final m = (data['error'] as Map)['message'];
    if (m is String && m.isNotEmpty) return m;
  }
  return null;
}

/// 호출을 감싸 dio/파싱 예외를 [Failure]로 통일한다.
Future<T> guardApi<T>(Future<T> Function() body) async {
  try {
    return await body();
  } on DioException catch (e) {
    throw mapDioException(e);
  } on Failure {
    rethrow;
  } on FormatException catch (e) {
    throw ServerFailure('서버 응답을 해석할 수 없습니다. (${e.message})');
  } on TypeError {
    throw const ServerFailure('서버 응답 형식이 올바르지 않습니다.');
  }
}
