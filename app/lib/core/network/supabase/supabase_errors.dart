import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../error/failure.dart';

/// Supabase(Postgrest / Auth / Functions) 및 네트워크 예외 → [Failure].
Failure mapSupabaseError(Object error) {
  if (error is Failure) return error;

  if (error is FunctionException) return _fromFunction(error);

  if (error is PostgrestException) {
    final code = error.code ?? '';
    final msg = error.message;
    if (code == 'PGRST116') return const NotFoundFailure();
    if (code == 'PGRST301' ||
        code == '401' ||
        code == '42501' ||
        msg.toLowerCase().contains('jwt')) {
      return const UnauthorizedFailure();
    }
    if (code == '23505') {
      return const ConflictFailure('이미 존재하는 항목입니다.');
    }
    if (code.startsWith('PGRST1') || code.startsWith('22')) {
      return InvalidRequestFailure('요청이 올바르지 않습니다. ($msg)');
    }
    return ServerFailure('서버에서 오류가 발생했습니다. ($msg)');
  }

  if (error is AuthRetryableFetchException) return const ConnectionFailure();
  if (error is AuthException) {
    final status = int.tryParse(error.statusCode ?? '');
    if (status == 429) {
      return const ServerFailure('요청이 너무 많습니다. 잠시 후 다시 시도하세요.');
    }
    return const UnauthorizedFailure();
  }

  if (_isNetworkError(error)) return const ConnectionFailure();

  if (error is FormatException) {
    return ServerFailure('서버 응답을 해석할 수 없습니다. (${error.message})');
  }
  if (error is TypeError) {
    return const ServerFailure('서버 응답 형식이 올바르지 않습니다.');
  }
  return UnknownFailure(error.toString());
}

bool _isNetworkError(Object e) =>
    e is SocketException ||
    e is HttpException ||
    e is TimeoutException ||
    e is HandshakeException ||
    // package:http의 ClientException (직접 의존하지 않으므로 이름으로 판별)
    e.runtimeType.toString() == 'ClientException';

Failure _fromFunction(FunctionException e) {
  final message = extractFunctionMessage(e.details);
  switch (e.status) {
    case 401:
    case 403:
      return const UnauthorizedFailure();
    case 404:
      return NotFoundFailure(message ?? '대상을 찾을 수 없습니다.');
    case 409:
      return ConflictFailure(message ?? '현재 상태에서는 처리할 수 없습니다.');
    case 429:
      return ServerFailure(message ?? '요청이 너무 많습니다. 잠시 후 다시 시도하세요.');
    case 400:
    case 422:
      return message == null
          ? const InvalidRequestFailure()
          : InvalidRequestFailure(message);
    default:
      if (e.status >= 500) {
        return ServerFailure(message ?? '서버에서 오류가 발생했습니다.');
      }
      return UnknownFailure(message ?? '요청을 처리하지 못했습니다. (${e.status})');
  }
}

/// `{"error":{"code","message"}}` 형식의 메시지를 꺼낸다.
String? extractFunctionMessage(Object? details) {
  var data = details;
  if (data is String) {
    try {
      data = jsonDecode(data);
    } on FormatException {
      return null;
    }
  }
  if (data is Map && data['error'] is Map) {
    final m = (data['error'] as Map)['message'];
    if (m is String && m.isNotEmpty) return m;
  }
  return null;
}

/// 호출을 감싸 모든 예외를 [Failure]로 통일한다.
Future<T> guardSupabase<T>(Future<T> Function() body) async {
  try {
    return await body();
  } catch (e) {
    throw mapSupabaseError(e);
  }
}
