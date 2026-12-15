import 'dart:convert';
import 'dart:io';

import 'package:device_calendar/device_calendar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'demo.dart' show DemoMeetup;

/// Qué ha pasado con el calendario del móvil al apuntarse o desapuntarse.
enum CalendarResult { added, removed, noPermission, failed, nothing }

/// Las quedadas a las que voy, en el calendario del móvil: al apuntarme se
/// crea el evento y al desapuntarme (o si se cancela) se borra.
///
/// Qué evento es de qué quedada se guarda en el móvil, en
/// `meetup_calendar.json` (id de la quedada → calendario y evento).
class MeetupCalendar {
  MeetupCalendar._();

  /// Los tests las sustituyen.
  static Future<String?> Function(DemoMeetup m, String? oldRef) addEvent =
      _addEvent;
  static Future<void> Function(String ref) removeEvent = _removeEvent;
  static Future<Map<String, String>> Function() load = _load;
  static Future<void> Function(Map<String, String> refs) save = _save;

  /// Pone o quita el evento según mi respuesta a la quedada.
  static Future<CalendarResult> sync(DemoMeetup m) async {
    try {
      final refs = await load();
      final ref = refs[m.id];
      final going = m.myResponse == 'going' && !m.cancelled;
      if (going) {
        if (m.startsAt == null) return CalendarResult.nothing;
        final newRef = await addEvent(m, ref);
        if (newRef == null) return CalendarResult.noPermission;
        refs[m.id] = newRef;
        await save(refs);
        return ref == null ? CalendarResult.added : CalendarResult.nothing;
      }
      if (ref == null) return CalendarResult.nothing;
      await removeEvent(ref);
      refs.remove(m.id);
      await save(refs);
      return CalendarResult.removed;
    } catch (e) {
      debugPrint('Calendario: $e');
      return CalendarResult.failed;
    }
  }

  /// La quedada se ha cancelado: fuera su evento.
  static Future<void> forget(String meetupId) async {
    try {
      final refs = await load();
      final ref = refs.remove(meetupId);
      if (ref == null) return;
      await removeEvent(ref);
      await save(refs);
    } catch (_) {}
  }
}

final _plugin = DeviceCalendarPlugin();
bool _tzReady = false;

Future<bool> _permission() async {
  final has = await _plugin.hasPermissions();
  if (has.data == true) return true;
  final asked = await _plugin.requestPermissions();
  return asked.data == true;
}

/// Calendario por defecto del móvil en el que se pueda escribir. Si el
/// móvil no tiene ninguno (sin cuenta de Google, por ejemplo), se crea uno
/// local llamado «MotoVerse».
Future<String?> _calendarId() async {
  final r = await _plugin.retrieveCalendars();
  final writable = [
    for (final c in r.data ?? const <Calendar>[])
      if (c.isReadOnly != true && c.id != null) c,
  ];
  if (writable.isEmpty) {
    final c = await _plugin.createCalendar(
      'MotoVerse',
      calendarColor: const Color(0xFFFF7A2F),
      localAccountName: 'MotoVerse',
    );
    return c.isSuccess ? c.data : null;
  }
  return (writable.where((c) => c.isDefault == true).firstOrNull ??
          writable.first)
      .id;
}

/// Crea (o actualiza, si ya estaba) el evento. Devuelve «calendario|evento»,
/// o null si no hay permiso.
Future<String?> _addEvent(DemoMeetup m, String? oldRef) async {
  if (!await _permission()) return null;
  if (!_tzReady) {
    tzdata.initializeTimeZones();
    _tzReady = true;
  }
  final old = oldRef?.split('|');
  final calendarId = old?.first ?? await _calendarId();
  if (calendarId == null) throw StateError('NO_CALENDAR');
  // El instante es el mismo en UTC; el calendario lo enseña en tu hora.
  final start = tz.TZDateTime.from(m.startsAt!, tz.UTC);
  final place = [m.place, m.city].where((s) => s.trim().isNotEmpty).join(', ');
  final event = Event(
    calendarId,
    eventId: old?.last,
    title: '🏍️ ${m.title}',
    start: start,
    end: start.add(const Duration(hours: 3)),
    location: place.isEmpty ? null : place,
    description: [
      if (m.description?.trim().isNotEmpty == true) m.description!.trim(),
      if (m.organizer != null) 'Organiza ${m.organizer}.',
      'Quedada de MotoVerse.',
    ].join('\n\n'),
    reminders: [
      Reminder(minutes: 60 * 24),
      Reminder(minutes: 60),
    ],
  );
  final r = await _plugin.createOrUpdateEvent(event);
  final id = r?.data;
  if (r == null || !r.isSuccess || id == null) throw StateError('NO_EVENT');
  return '$calendarId|$id';
}

Future<void> _removeEvent(String ref) async {
  final parts = ref.split('|');
  if (parts.length != 2) return;
  if (!await _permission()) return;
  await _plugin.deleteEvent(parts.first, parts.last);
}

Future<File> _file() async => File(
  '${(await getApplicationSupportDirectory()).path}/meetup_calendar.json',
);

Future<Map<String, String>> _load() async {
  final f = await _file();
  if (!await f.exists()) return {};
  try {
    return (jsonDecode(await f.readAsString()) as Map).cast<String, String>();
  } catch (_) {
    return {};
  }
}

Future<void> _save(Map<String, String> refs) async {
  final f = await _file();
  await f.writeAsString(jsonEncode(refs));
}
