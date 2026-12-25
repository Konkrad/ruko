// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'places_cubit.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

T _$identity<T>(T value) => value;

final _privateConstructorUsedError = UnsupportedError(
  'It seems like you constructed your class using `MyClass._()`. This constructor is only meant to be used by freezed and you are not supposed to need it nor use it.\nPlease check the documentation here for more information: https://github.com/rrousselGit/freezed#adding-getters-and-methods-to-our-models',
);

/// @nodoc
mixin _$PlacesState {
  TaskStatus get status => throw _privateConstructorUsedError;

  /// Whether the user didn't allow access to the location of photos.
  bool get denied => throw _privateConstructorUsedError;

  /// How many photos were checked for a location, out of [total].
  int get checked => throw _privateConstructorUsedError;
  int get total => throw _privateConstructorUsedError;

  /// The places with most photos first.
  List<Place> get places => throw _privateConstructorUsedError;

  /// Create a copy of PlacesState
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $PlacesStateCopyWith<PlacesState> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $PlacesStateCopyWith<$Res> {
  factory $PlacesStateCopyWith(
    PlacesState value,
    $Res Function(PlacesState) then,
  ) = _$PlacesStateCopyWithImpl<$Res, PlacesState>;
  @useResult
  $Res call({
    TaskStatus status,
    bool denied,
    int checked,
    int total,
    List<Place> places,
  });
}

/// @nodoc
class _$PlacesStateCopyWithImpl<$Res, $Val extends PlacesState>
    implements $PlacesStateCopyWith<$Res> {
  _$PlacesStateCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of PlacesState
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? status = null,
    Object? denied = null,
    Object? checked = null,
    Object? total = null,
    Object? places = null,
  }) {
    return _then(
      _value.copyWith(
            status:
                null == status
                    ? _value.status
                    : status // ignore: cast_nullable_to_non_nullable
                        as TaskStatus,
            denied:
                null == denied
                    ? _value.denied
                    : denied // ignore: cast_nullable_to_non_nullable
                        as bool,
            checked:
                null == checked
                    ? _value.checked
                    : checked // ignore: cast_nullable_to_non_nullable
                        as int,
            total:
                null == total
                    ? _value.total
                    : total // ignore: cast_nullable_to_non_nullable
                        as int,
            places:
                null == places
                    ? _value.places
                    : places // ignore: cast_nullable_to_non_nullable
                        as List<Place>,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$PlacesStateImplCopyWith<$Res>
    implements $PlacesStateCopyWith<$Res> {
  factory _$$PlacesStateImplCopyWith(
    _$PlacesStateImpl value,
    $Res Function(_$PlacesStateImpl) then,
  ) = __$$PlacesStateImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    TaskStatus status,
    bool denied,
    int checked,
    int total,
    List<Place> places,
  });
}

/// @nodoc
class __$$PlacesStateImplCopyWithImpl<$Res>
    extends _$PlacesStateCopyWithImpl<$Res, _$PlacesStateImpl>
    implements _$$PlacesStateImplCopyWith<$Res> {
  __$$PlacesStateImplCopyWithImpl(
    _$PlacesStateImpl _value,
    $Res Function(_$PlacesStateImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of PlacesState
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? status = null,
    Object? denied = null,
    Object? checked = null,
    Object? total = null,
    Object? places = null,
  }) {
    return _then(
      _$PlacesStateImpl(
        status:
            null == status
                ? _value.status
                : status // ignore: cast_nullable_to_non_nullable
                    as TaskStatus,
        denied:
            null == denied
                ? _value.denied
                : denied // ignore: cast_nullable_to_non_nullable
                    as bool,
        checked:
            null == checked
                ? _value.checked
                : checked // ignore: cast_nullable_to_non_nullable
                    as int,
        total:
            null == total
                ? _value.total
                : total // ignore: cast_nullable_to_non_nullable
                    as int,
        places:
            null == places
                ? _value._places
                : places // ignore: cast_nullable_to_non_nullable
                    as List<Place>,
      ),
    );
  }
}

/// @nodoc

class _$PlacesStateImpl implements _PlacesState {
  const _$PlacesStateImpl({
    this.status = TaskStatus.initial,
    this.denied = false,
    this.checked = 0,
    this.total = 0,
    final List<Place> places = const [],
  }) : _places = places;

  @override
  @JsonKey()
  final TaskStatus status;

  /// Whether the user didn't allow access to the location of photos.
  @override
  @JsonKey()
  final bool denied;

  /// How many photos were checked for a location, out of [total].
  @override
  @JsonKey()
  final int checked;
  @override
  @JsonKey()
  final int total;

  /// The places with most photos first.
  final List<Place> _places;

  /// The places with most photos first.
  @override
  @JsonKey()
  List<Place> get places {
    if (_places is EqualUnmodifiableListView) return _places;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_places);
  }

  @override
  String toString() {
    return 'PlacesState(status: $status, denied: $denied, checked: $checked, total: $total, places: $places)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$PlacesStateImpl &&
            (identical(other.status, status) || other.status == status) &&
            (identical(other.denied, denied) || other.denied == denied) &&
            (identical(other.checked, checked) || other.checked == checked) &&
            (identical(other.total, total) || other.total == total) &&
            const DeepCollectionEquality().equals(other._places, _places));
  }

  @override
  int get hashCode => Object.hash(
    runtimeType,
    status,
    denied,
    checked,
    total,
    const DeepCollectionEquality().hash(_places),
  );

  /// Create a copy of PlacesState
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$PlacesStateImplCopyWith<_$PlacesStateImpl> get copyWith =>
      __$$PlacesStateImplCopyWithImpl<_$PlacesStateImpl>(this, _$identity);
}

abstract class _PlacesState implements PlacesState {
  const factory _PlacesState({
    final TaskStatus status,
    final bool denied,
    final int checked,
    final int total,
    final List<Place> places,
  }) = _$PlacesStateImpl;

  @override
  TaskStatus get status;

  /// Whether the user didn't allow access to the location of photos.
  @override
  bool get denied;

  /// How many photos were checked for a location, out of [total].
  @override
  int get checked;
  @override
  int get total;

  /// The places with most photos first.
  @override
  List<Place> get places;

  /// Create a copy of PlacesState
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$PlacesStateImplCopyWith<_$PlacesStateImpl> get copyWith =>
      throw _privateConstructorUsedError;
}
