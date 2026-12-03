import '../../features/channels/data/datasources/channel_remote_data_source.dart';
import '../../features/queue/data/datasources/queue_remote_data_source.dart';
import '../../features/summary/data/datasources/summary_remote_data_source.dart';

/// 백엔드 한 종류(로컬 API / 가짜 / 추후 Supabase)가 제공해야 하는 데이터 소스 묶음.
abstract interface class AppBackend
    implements
        SummaryRemoteDataSource,
        QueueRemoteDataSource,
        ChannelRemoteDataSource {}
