import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_client.dart';
import '../data/class_model.dart';
import '../data/classes_repository.dart';

final classesRepositoryProvider = Provider<ClassesRepository>(
  (ref) => SupabaseClassesRepository(ref.watch(supabaseProvider)),
);

class ClassesNotifier extends AsyncNotifier<List<SchoolClass>> {
  @override
  FutureOr<List<SchoolClass>> build() {
    return ref.watch(classesRepositoryProvider).fetchClasses();
  }

  Future<String> saveClass({
    String? classId,
    required String name,
    int? displayOrder,
    required List<SectionInput> sections,
  }) async {
    final savedId = await ref.read(classesRepositoryProvider).saveClass(
          classId: classId,
          name: name,
          displayOrder: displayOrder,
          sections: sections,
        );
    state = AsyncData(await ref.read(classesRepositoryProvider).fetchClasses());
    return savedId;
  }

  Future<void> deleteClass(String classId) async {
    await ref.read(classesRepositoryProvider).deleteClass(classId);
    final current = state.value ?? const [];
    state = AsyncData(current.where((c) => c.id != classId).toList());
  }
}

final classesProvider =
    AsyncNotifierProvider<ClassesNotifier, List<SchoolClass>>(
  ClassesNotifier.new,
);

class SectionDraft {
  const SectionDraft({
    required this.localKey,
    this.id,
    required this.name,
    this.classTeacherId,
    this.clearClassTeacher = false,
  });

  final String localKey;
  final String? id;
  final String name;
  final String? classTeacherId;
  final bool clearClassTeacher;

  SectionDraft copyWith({String? name, bool? clearClassTeacher}) {
    return SectionDraft(
      localKey: localKey,
      id: id,
      name: name ?? this.name,
      classTeacherId: classTeacherId,
      clearClassTeacher: clearClassTeacher ?? this.clearClassTeacher,
    );
  }
}

class ClassFormState {
  const ClassFormState({
    this.isLoading = false,
    this.isSaving = false,
    this.loadError,
    this.saveError,
    this.classId,
    this.className = '',
    this.displayOrder = 1,
    this.sections = const [],
  });

  final bool isLoading;
  final bool isSaving;
  final String? loadError;
  final String? saveError;
  final String? classId;
  final String className;
  final int displayOrder;
  final List<SectionDraft> sections;

  bool get isEditMode => classId != null;

  ClassFormState copyWith({
    bool? isLoading,
    bool? isSaving,
    String? loadError,
    bool clearLoadError = false,
    String? saveError,
    bool clearSaveError = false,
    String? classId,
    String? className,
    int? displayOrder,
    List<SectionDraft>? sections,
  }) {
    return ClassFormState(
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
      saveError: clearSaveError ? null : (saveError ?? this.saveError),
      classId: classId ?? this.classId,
      className: className ?? this.className,
      displayOrder: displayOrder ?? this.displayOrder,
      sections: sections ?? this.sections,
    );
  }
}

class ClassFormNotifier extends Notifier<ClassFormState> {
  int _keyCounter = 0;

  String _nextKey() {
    _keyCounter += 1;
    return 'sec_$_keyCounter';
  }

  @override
  ClassFormState build() {
    return ClassFormState(
      sections: [
        SectionDraft(localKey: _nextKey(), name: 'A'),
        SectionDraft(localKey: _nextKey(), name: 'B'),
      ],
    );
  }

  Future<void> initialize(String? classId) async {
    if (classId == null) {
      final classes = ref.read(classesProvider).value ?? const <SchoolClass>[];
      final nextOrder = classes.isEmpty
          ? 1
          : classes
                  .map((c) => c.displayOrder)
                  .reduce((a, b) => a > b ? a : b) +
              1;
      state = ClassFormState(
        displayOrder: nextOrder,
        sections: [
          SectionDraft(localKey: _nextKey(), name: 'A'),
          SectionDraft(localKey: _nextKey(), name: 'B'),
        ],
      );
      return;
    }

    state = state.copyWith(
      isLoading: true,
      clearLoadError: true,
      clearSaveError: true,
    );

    try {
      final cached = (ref.read(classesProvider).value ?? const <SchoolClass>[])
          .where((c) => c.id == classId)
          .firstOrNull;
      final schoolClass = cached ??
          await ref.read(classesRepositoryProvider).fetchClassById(classId);

      if (schoolClass == null) {
        state = state.copyWith(
          isLoading: false,
          loadError: 'Class not found.',
        );
        return;
      }

      state = ClassFormState(
        classId: schoolClass.id,
        className: schoolClass.name,
        displayOrder: schoolClass.displayOrder,
        sections: schoolClass.sections
            .map(
              (s) => SectionDraft(
                localKey: s.id,
                id: s.id,
                name: s.name,
                classTeacherId: s.classTeacherId,
              ),
            )
            .toList(),
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        loadError: e.toString(),
      );
    }
  }

  void setClassName(String value) {
    state = state.copyWith(className: value, clearSaveError: true);
  }

  void setDisplayOrder(int value) {
    state = state.copyWith(displayOrder: value, clearSaveError: true);
  }

  void toggleQuickSection(String label) {
    final lower = label.trim().toLowerCase();
    final existingIdx = state.sections.indexWhere(
      (s) => s.name.trim().toLowerCase() == lower,
    );
    if (existingIdx != -1) {
      final updated = [...state.sections]..removeAt(existingIdx);
      state = state.copyWith(sections: updated, clearSaveError: true);
    } else {
      state = state.copyWith(
        sections: [
          ...state.sections,
          SectionDraft(localKey: _nextKey(), name: label.trim()),
        ],
        clearSaveError: true,
      );
    }
  }

  String? addCustomSection(String rawName) {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty) {
      return 'Section name cannot be empty';
    }
    final exists = state.sections.any(
      (s) => s.name.trim().toLowerCase() == trimmed.toLowerCase(),
    );
    if (exists) {
      return 'Section "$trimmed" is already added';
    }
    state = state.copyWith(
      sections: [
        ...state.sections,
        SectionDraft(localKey: _nextKey(), name: trimmed),
      ],
      clearSaveError: true,
    );
    return null;
  }

  void renameSection(String localKey, String newName) {
    state = state.copyWith(
      sections: [
        for (final s in state.sections)
          if (s.localKey == localKey) s.copyWith(name: newName) else s,
      ],
      clearSaveError: true,
    );
  }

  void unassignSectionTeacher(String localKey) {
    state = state.copyWith(
      sections: [
        for (final s in state.sections)
          if (s.localKey == localKey) s.copyWith(clearClassTeacher: true) else s,
      ],
      clearSaveError: true,
    );
  }

  void removeSection(String localKey) {
    state = state.copyWith(
      sections: state.sections.where((s) => s.localKey != localKey).toList(),
      clearSaveError: true,
    );
  }

  Future<bool> submit() async {
    final trimmedClass = state.className.trim();
    if (trimmedClass.isEmpty) {
      state = state.copyWith(saveError: 'Class name is required.');
      return false;
    }

    final existingClasses =
        ref.read(classesProvider).value ?? const <SchoolClass>[];
    final duplicateClass = existingClasses.any(
      (c) =>
          c.id != state.classId &&
          c.name.trim().toLowerCase() == trimmedClass.toLowerCase(),
    );
    if (duplicateClass) {
      state = state.copyWith(saveError: 'Class "$trimmedClass" already exists.');
      return false;
    }

    if (state.sections.isEmpty) {
      state = state.copyWith(saveError: 'At least one section is required.');
      return false;
    }

    final seenSections = <String>{};
    final sectionInputs = <SectionInput>[];
    for (final sec in state.sections) {
      final trimmedSec = sec.name.trim();
      if (trimmedSec.isEmpty) {
        state = state.copyWith(saveError: 'Section name cannot be empty.');
        return false;
      }
      final key = trimmedSec.toLowerCase();
      if (!seenSections.add(key)) {
        state = state.copyWith(
          saveError: 'Duplicate section name "$trimmedSec" in class.',
        );
        return false;
      }
      sectionInputs.add(
        SectionInput(
          id: sec.id,
          name: trimmedSec,
          clearClassTeacher: sec.clearClassTeacher,
        ),
      );
    }

    state = state.copyWith(isSaving: true, clearSaveError: true);

    try {
      await ref.read(classesProvider.notifier).saveClass(
            classId: state.classId,
            name: trimmedClass,
            displayOrder: state.displayOrder,
            sections: sectionInputs,
          );
      state = state.copyWith(isSaving: false);
      return true;
    } catch (e) {
      state = state.copyWith(
        isSaving: false,
        saveError: e.toString(),
      );
      return false;
    }
  }
}

final classFormProvider =
    NotifierProvider.autoDispose<ClassFormNotifier, ClassFormState>(
  ClassFormNotifier.new,
);
