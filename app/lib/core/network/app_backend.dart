import '../../features/channels/data/datasources/channel_remote_data_source.dart';
import '../../features/queue/data/datasources/queue_remote_data_source.dart';
import '../../features/summary/data/datasources/summary_remote_data_source.dart';
import '../../features/youtube/data/datasources/youtube_remote_data_source.dart';

/// 백엔드 한 종류(Supabase / 가짜)가 제공해야 하는 데이터 소스 묶음.
abstract interface class AppBackend
    implements
        SummaryRemoteDataSource,
        QueueRemoteDataSource,
        ChannelRemoteDataSource,
        YoutubeRemoteDataSource {}
