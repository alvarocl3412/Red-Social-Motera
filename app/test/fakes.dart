import 'package:rodada/data/ads_service.dart';
import 'package:rodada/data/ride_draft.dart';
import 'package:rodada/screens/settings/settings_screen.dart';
import 'package:rodada/data/meetup_calendar.dart';
import 'package:rodada/data/push_service.dart';
import 'package:rodada/screens/auth/recover_password_screen.dart';
import 'package:rodada/data/media_actions.dart';
import 'package:rodada/data/uploads.dart';
import 'package:rodada/screens/routes/generator_view.dart';
import 'package:rodada/data/api_client.dart';
import 'package:rodada/data/routes_service.dart';
import 'package:rodada/screens/routes/discover_view.dart';
import 'package:rodada/data/stories_service.dart';
import 'package:rodada/screens/stories/create_story_screen.dart';
import 'package:rodada/screens/stories/story_editor_screen.dart';
import 'package:rodada/data/achievements.dart';
import 'package:rodada/data/clubs_service.dart';
import 'package:rodada/data/feed_service.dart';
import 'package:rodada/data/garage_service.dart';
import 'package:rodada/data/location_service.dart';
import 'package:rodada/data/meetups_service.dart';
import 'package:rodada/data/messages_service.dart';
import 'package:rodada/data/notifications_service.dart';
import 'package:rodada/data/posts_service.dart';
import 'package:rodada/data/settings_service.dart';
import 'package:rodada/data/rides_service.dart';
import 'package:rodada/data/session.dart';
import 'package:rodada/data/users_service.dart';
import 'package:rodada/screens/home/feed_screen.dart';
import 'package:rodada/screens/intro_screen.dart';
import 'package:rodada/screens/meetups/meetups_screen.dart';
import 'package:rodada/screens/record/record_screen.dart';
import 'package:rodada/widgets/ride_map.dart';

const testMe = Me(id: 'me', username: 'yo', name: 'Yo');

/// Sustituye todas las llamadas a la API y al GPS por respuestas vacías,
/// para que las pantallas no salgan a internet en los tests.
void installFakeApi() {
  Session.set(testMe);
  RecordScreen.positions = () => const Stream.empty();
  RecordScreen.permission = () async => null;
  RideMap.showTiles = false;
  MediaActions.saveToGallery = (items) async => items.length;
  MediaActions.share = (items, {text}) async {};
  Uploads.pickPhoto = ({required source, maxSide = 1600}) async => null;
  Uploads.upload = (purpose, bytes, {contentType = 'image/jpeg'}) async =>
      throw const ApiException(0, 'NETWORK', 'sin red en los tests');
  MyRidesApi.rides = () async => const [];
  MyRidesApi.trips = () async => const [];
  RoutesApi.mine = () async => const [];
  Push.start = () async {};
  RideDraft.load = () async => null;
  RideDraft.save = (_) async {};
  RideDraft.clear = () async {};
  Ads.preload = () {};
  Ads.showRewarded = () async => AdResult.unavailable;
  SettingsScreen.adPrivacyRequired = () async => false;
  SettingsApi.notifications = () async => {
    for (final k in SettingsApi.notifKeys) k: true,
  };
  SettingsApi.setNotifications = (c) async => {
    for (final k in SettingsApi.notifKeys) k: true,
    ...c,
  };
  SettingsApi.isPrivate = () async => false;
  SettingsApi.setPrivate = (_) async {};
  SettingsApi.blocked = ({cursor}) async => const Paged([], null);
  SettingsApi.pendingRequests = () async => 0;
  Push.stop = () async {};
  MeetupCalendar.addEvent = (m, old) async => old ?? 'cal|ev-${m.id}';
  MeetupCalendar.removeEvent = (ref) async {};
  final calendarRefs = <String, String>{};
  MeetupCalendar.load = () async => Map.of(calendarRefs);
  MeetupCalendar.save = (refs) async => calendarRefs
    ..clear()
    ..addAll(refs);
  RoutesApi.delete = (id) async {};
  RecoverPasswordScreen.sendReset = (email) async {};
  StoriesApi.feed = () async => const [];
  RoutesApi.search = (q, {cursor}) async => const Paged([], null);
  RoutesApi.get = (id) async => throw const ApiException(404, 'NOT_FOUND', 'x');
  MyRidesApi.track = (url) async => const [];
  GeneratorView.location = () async =>
      const LocationResult.ok(LatLng(43.35, -4.05));
  GeneratorView.placeName = (lat, lng) async => 'Torrelavega';
  GeneratorView.geocode = (t) async => null;
  DiscoverView.location = () async =>
      const LocationResult.fail(LocationProblem.denied);
  CreateStoryScreen.cameras = () async => const [];
  StoriesApi.markSeen = (_) async {};
  StoriesApi.delete = (_) async {};
  StoryEditorScreen.placeName = () async => null;
  StoryEditorScreen.lastRide = () async => null;
  StoryEditorScreen.mainBike = () async => null;
  IntroScreen.resume = () async => false;
  Session.loader = () async => testMe;
  const noLocation = LocationResult.fail(LocationProblem.denied);
  FeedScreen.loader = ({cursor, near}) async => const FeedPage([], null);
  FeedScreen.location = () async => noLocation;
  MeetupsScreen.location = () async => noLocation;
  MeetupsApi.search = ({near, radiusKm = 50, text, clubId, cursor}) async =>
      const Paged([], null);
  MeetupsApi.mine = ({past = false, cursor}) async => const Paged([], null);
  ClubsApi.mine = () async => const [];
  ClubsApi.meetups = (id, {cursor}) async => const Paged([], null);
  PostsApi.comments = (id, {cursor}) async => const Paged([], null);
  PostsApi.byUser = (id, {cursor}) async => const Paged([], null);
  NotificationsApi.unread = () async => (notifications: 0, conversations: 0);
  NotificationsApi.list = ({cursor}) async => const Paged([], null);
  NotificationsApi.markAllRead = () async {};
  NotificationsApi.delete = (id) async {};
  UsersApi.followRequests = ({cursor}) async => const Paged([], null);
  UsersApi.search = (text, {cursor}) async => const Paged([], null);
  UsersApi.me = () async => UserProfile.fromJson(const {
    'id': 'me',
    'username': 'yo',
    'display_name': 'Yo',
    'relationship': {'is_me': true, 'can_see_content': true},
  });
  MessagesApi.list = ({cursor}) async => const Paged([], null);
  GarageApi.list = (userId) async => const [];
  AchievementsApi.forUser = (userId, {required km, required followers}) async =>
      const [];
}
