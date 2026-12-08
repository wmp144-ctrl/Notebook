import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/note.dart';
import '../data/repositories/settings_repository.dart';

enum HomeViewMode { grid, list }

@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.viewMode = HomeViewMode.grid,
    this.sort = NoteSort.updatedDesc,
    this.lastFolderId,
    this.lockEnabled = false,
    this.pinHash,
    this.pinSalt,
    this.trashRetentionDays = 30,
  });

  final ThemeMode themeMode;
  final HomeViewMode viewMode;
  final NoteSort sort;
  final String? lastFolderId;
  final bool lockEnabled;
  final String? pinHash;
  final String? pinSalt;
  final int trashRetentionDays;

  bool get hasPin => lockEnabled && pinHash != null && pinSalt != null;

  AppSettings copyWith({
    ThemeMode? themeMode,
    HomeViewMode? viewMode,
    NoteSort? sort,
    Object? lastFolderId = _unset,
    bool? lockEnabled,
    Object? pinHash = _unset,
    Object? pinSalt = _unset,
    int? trashRetentionDays,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      viewMode: viewMode ?? this.viewMode,
      sort: sort ?? this.sort,
      lastFolderId:
          identical(lastFolderId, _unset) ? this.lastFolderId : lastFolderId as String?,
      lockEnabled: lockEnabled ?? this.lockEnabled,
      pinHash: identical(pinHash, _unset) ? this.pinHash : pinHash as String?,
      pinSalt: identical(pinSalt, _unset) ? this.pinSalt : pinSalt as String?,
      trashRetentionDays: trashRetentionDays ?? this.trashRetentionDays,
    );
  }

  static AppSettings parse(Map<String, String> raw) {
    ThemeMode mode = ThemeMode.system;
    switch (raw[SettingsRepository.themeModeKey]) {
      case 'light':
        mode = ThemeMode.light;
        break;
      case 'dark':
        mode = ThemeMode.dark;
        break;
    }
    HomeViewMode view = HomeViewMode.grid;
    if (raw[SettingsRepository.viewModeKey] == HomeViewMode.list.name) {
      view = HomeViewMode.list;
    }
    NoteSort sort = NoteSort.updatedDesc;
    for (final NoteSort value in NoteSort.values) {
      if (value.name == raw[SettingsRepository.sortKey]) sort = value;
    }
    return AppSettings(
      themeMode: mode,
      viewMode: view,
      sort: sort,
      lastFolderId: raw[SettingsRepository.lastFolderKey],
      lockEnabled: raw[SettingsRepository.lockEnabledKey] == '1',
      pinHash: raw[SettingsRepository.pinHashKey],
      pinSalt: raw[SettingsRepository.pinSaltKey],
      trashRetentionDays:
          int.tryParse(raw[SettingsRepository.trashRetentionKey] ?? '') ?? 30,
    );
  }
}

const Object _unset = Object();

class SettingsController extends StateNotifier<AppSettings> {
  SettingsController(this._repository, AppSettings initial) : super(initial);

  final SettingsRepository _repository;

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await _repository.write(SettingsRepository.themeModeKey, mode.name);
  }

  Future<void> setViewMode(HomeViewMode mode) async {
    state = state.copyWith(viewMode: mode);
    await _repository.write(SettingsRepository.viewModeKey, mode.name);
  }

  Future<void> setSort(NoteSort sort) async {
    state = state.copyWith(sort: sort);
    await _repository.write(SettingsRepository.sortKey, sort.name);
  }

  Future<void> setLastFolder(String? folderId) async {
    state = state.copyWith(lastFolderId: folderId);
    await _repository.write(SettingsRepository.lastFolderKey, folderId ?? '');
  }

  Future<void> setTrashRetention(int days) async {
    state = state.copyWith(trashRetentionDays: days);
    await _repository.write(SettingsRepository.trashRetentionKey, days.toString());
  }

  /// Stores a salted SHA-256 hash. The PIN itself is never written to disk.
  Future<void> setPin(String pin) async {
    final String salt = _newSalt();
    final String hash = _hash(pin, salt);
    state = state.copyWith(lockEnabled: true, pinHash: hash, pinSalt: salt);
    await _repository.writeAll(<String, String>{
      SettingsRepository.lockEnabledKey: '1',
      SettingsRepository.pinHashKey: hash,
      SettingsRepository.pinSaltKey: salt,
    });
  }

  Future<void> removePin() async {
    state = state.copyWith(lockEnabled: false, pinHash: null, pinSalt: null);
    await _repository.write(SettingsRepository.lockEnabledKey, '0');
    await _repository.remove(SettingsRepository.pinHashKey);
    await _repository.remove(SettingsRepository.pinSaltKey);
  }

  bool verifyPin(String pin) {
    final String? hash = state.pinHash;
    final String? salt = state.pinSalt;
    if (hash == null || salt == null) return false;
    return _hash(pin, salt) == hash;
  }

  String _hash(String pin, String salt) {
    final List<int> bytes = utf8.encode('$salt::$pin::notebook-lock');
    return base64UrlEncode(sha256.convert(bytes).bytes);
  }

  String _newSalt() {
    final Random random = Random.secure();
    final List<int> values = List<int>.generate(16, (_) => random.nextInt(256));
    return base64UrlEncode(values);
  }
}
