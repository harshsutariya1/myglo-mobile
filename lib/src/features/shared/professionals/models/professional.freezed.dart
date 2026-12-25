// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'professional.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$Professional {

 String get id; String get providerId; String get name;/// e.g. `Senior stylist`.
 String? get title; String? get photoUrl;/// Takes new bookings. Clients only ever see active professionals.
 bool get isActive; bool get isOwner;/// Does every service, including ones added later. Otherwise only
/// [serviceIds].
 bool get allServices; Set<String> get serviceIds;/// Their own weekly hours, or null when they work whenever the salon is
/// open. Own hours only count while the salon is open too.
 WeeklySchedule? get hours;
/// Create a copy of Professional
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ProfessionalCopyWith<Professional> get copyWith => _$ProfessionalCopyWithImpl<Professional>(this as Professional, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Professional&&(identical(other.id, id) || other.id == id)&&(identical(other.providerId, providerId) || other.providerId == providerId)&&(identical(other.name, name) || other.name == name)&&(identical(other.title, title) || other.title == title)&&(identical(other.photoUrl, photoUrl) || other.photoUrl == photoUrl)&&(identical(other.isActive, isActive) || other.isActive == isActive)&&(identical(other.isOwner, isOwner) || other.isOwner == isOwner)&&(identical(other.allServices, allServices) || other.allServices == allServices)&&const DeepCollectionEquality().equals(other.serviceIds, serviceIds)&&(identical(other.hours, hours) || other.hours == hours));
}


@override
int get hashCode => Object.hash(runtimeType,id,providerId,name,title,photoUrl,isActive,isOwner,allServices,const DeepCollectionEquality().hash(serviceIds),hours);

@override
String toString() {
  return 'Professional(id: $id, providerId: $providerId, name: $name, title: $title, photoUrl: $photoUrl, isActive: $isActive, isOwner: $isOwner, allServices: $allServices, serviceIds: $serviceIds, hours: $hours)';
}


}

/// @nodoc
abstract mixin class $ProfessionalCopyWith<$Res>  {
  factory $ProfessionalCopyWith(Professional value, $Res Function(Professional) _then) = _$ProfessionalCopyWithImpl;
@useResult
$Res call({
 String id, String providerId, String name, String? title, String? photoUrl, bool isActive, bool isOwner, bool allServices, Set<String> serviceIds, WeeklySchedule? hours
});




}
/// @nodoc
class _$ProfessionalCopyWithImpl<$Res>
    implements $ProfessionalCopyWith<$Res> {
  _$ProfessionalCopyWithImpl(this._self, this._then);

  final Professional _self;
  final $Res Function(Professional) _then;

/// Create a copy of Professional
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? providerId = null,Object? name = null,Object? title = freezed,Object? photoUrl = freezed,Object? isActive = null,Object? isOwner = null,Object? allServices = null,Object? serviceIds = null,Object? hours = freezed,}) {
  return _then(_self.copyWith(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,providerId: null == providerId ? _self.providerId : providerId // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,title: freezed == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String?,photoUrl: freezed == photoUrl ? _self.photoUrl : photoUrl // ignore: cast_nullable_to_non_nullable
as String?,isActive: null == isActive ? _self.isActive : isActive // ignore: cast_nullable_to_non_nullable
as bool,isOwner: null == isOwner ? _self.isOwner : isOwner // ignore: cast_nullable_to_non_nullable
as bool,allServices: null == allServices ? _self.allServices : allServices // ignore: cast_nullable_to_non_nullable
as bool,serviceIds: null == serviceIds ? _self.serviceIds : serviceIds // ignore: cast_nullable_to_non_nullable
as Set<String>,hours: freezed == hours ? _self.hours : hours // ignore: cast_nullable_to_non_nullable
as WeeklySchedule?,
  ));
}

}


/// Adds pattern-matching-related methods to [Professional].
extension ProfessionalPatterns on Professional {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Professional value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Professional() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Professional value)  $default,){
final _that = this;
switch (_that) {
case _Professional():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Professional value)?  $default,){
final _that = this;
switch (_that) {
case _Professional() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String providerId,  String name,  String? title,  String? photoUrl,  bool isActive,  bool isOwner,  bool allServices,  Set<String> serviceIds,  WeeklySchedule? hours)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Professional() when $default != null:
return $default(_that.id,_that.providerId,_that.name,_that.title,_that.photoUrl,_that.isActive,_that.isOwner,_that.allServices,_that.serviceIds,_that.hours);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String providerId,  String name,  String? title,  String? photoUrl,  bool isActive,  bool isOwner,  bool allServices,  Set<String> serviceIds,  WeeklySchedule? hours)  $default,) {final _that = this;
switch (_that) {
case _Professional():
return $default(_that.id,_that.providerId,_that.name,_that.title,_that.photoUrl,_that.isActive,_that.isOwner,_that.allServices,_that.serviceIds,_that.hours);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String providerId,  String name,  String? title,  String? photoUrl,  bool isActive,  bool isOwner,  bool allServices,  Set<String> serviceIds,  WeeklySchedule? hours)?  $default,) {final _that = this;
switch (_that) {
case _Professional() when $default != null:
return $default(_that.id,_that.providerId,_that.name,_that.title,_that.photoUrl,_that.isActive,_that.isOwner,_that.allServices,_that.serviceIds,_that.hours);case _:
  return null;

}
}

}

/// @nodoc


class _Professional extends Professional {
  const _Professional({required this.id, required this.providerId, required this.name, this.title, this.photoUrl, this.isActive = true, this.isOwner = false, this.allServices = true, final  Set<String> serviceIds = const <String>{}, this.hours}): _serviceIds = serviceIds,super._();
  

@override final  String id;
@override final  String providerId;
@override final  String name;
/// e.g. `Senior stylist`.
@override final  String? title;
@override final  String? photoUrl;
/// Takes new bookings. Clients only ever see active professionals.
@override@JsonKey() final  bool isActive;
@override@JsonKey() final  bool isOwner;
/// Does every service, including ones added later. Otherwise only
/// [serviceIds].
@override@JsonKey() final  bool allServices;
 final  Set<String> _serviceIds;
@override@JsonKey() Set<String> get serviceIds {
  if (_serviceIds is EqualUnmodifiableSetView) return _serviceIds;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableSetView(_serviceIds);
}

/// Their own weekly hours, or null when they work whenever the salon is
/// open. Own hours only count while the salon is open too.
@override final  WeeklySchedule? hours;

/// Create a copy of Professional
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ProfessionalCopyWith<_Professional> get copyWith => __$ProfessionalCopyWithImpl<_Professional>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _Professional&&(identical(other.id, id) || other.id == id)&&(identical(other.providerId, providerId) || other.providerId == providerId)&&(identical(other.name, name) || other.name == name)&&(identical(other.title, title) || other.title == title)&&(identical(other.photoUrl, photoUrl) || other.photoUrl == photoUrl)&&(identical(other.isActive, isActive) || other.isActive == isActive)&&(identical(other.isOwner, isOwner) || other.isOwner == isOwner)&&(identical(other.allServices, allServices) || other.allServices == allServices)&&const DeepCollectionEquality().equals(other._serviceIds, _serviceIds)&&(identical(other.hours, hours) || other.hours == hours));
}


@override
int get hashCode => Object.hash(runtimeType,id,providerId,name,title,photoUrl,isActive,isOwner,allServices,const DeepCollectionEquality().hash(_serviceIds),hours);

@override
String toString() {
  return 'Professional(id: $id, providerId: $providerId, name: $name, title: $title, photoUrl: $photoUrl, isActive: $isActive, isOwner: $isOwner, allServices: $allServices, serviceIds: $serviceIds, hours: $hours)';
}


}

/// @nodoc
abstract mixin class _$ProfessionalCopyWith<$Res> implements $ProfessionalCopyWith<$Res> {
  factory _$ProfessionalCopyWith(_Professional value, $Res Function(_Professional) _then) = __$ProfessionalCopyWithImpl;
@override @useResult
$Res call({
 String id, String providerId, String name, String? title, String? photoUrl, bool isActive, bool isOwner, bool allServices, Set<String> serviceIds, WeeklySchedule? hours
});




}
/// @nodoc
class __$ProfessionalCopyWithImpl<$Res>
    implements _$ProfessionalCopyWith<$Res> {
  __$ProfessionalCopyWithImpl(this._self, this._then);

  final _Professional _self;
  final $Res Function(_Professional) _then;

/// Create a copy of Professional
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? providerId = null,Object? name = null,Object? title = freezed,Object? photoUrl = freezed,Object? isActive = null,Object? isOwner = null,Object? allServices = null,Object? serviceIds = null,Object? hours = freezed,}) {
  return _then(_Professional(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,providerId: null == providerId ? _self.providerId : providerId // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,title: freezed == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String?,photoUrl: freezed == photoUrl ? _self.photoUrl : photoUrl // ignore: cast_nullable_to_non_nullable
as String?,isActive: null == isActive ? _self.isActive : isActive // ignore: cast_nullable_to_non_nullable
as bool,isOwner: null == isOwner ? _self.isOwner : isOwner // ignore: cast_nullable_to_non_nullable
as bool,allServices: null == allServices ? _self.allServices : allServices // ignore: cast_nullable_to_non_nullable
as bool,serviceIds: null == serviceIds ? _self._serviceIds : serviceIds // ignore: cast_nullable_to_non_nullable
as Set<String>,hours: freezed == hours ? _self.hours : hours // ignore: cast_nullable_to_non_nullable
as WeeklySchedule?,
  ));
}


}

// dart format on
