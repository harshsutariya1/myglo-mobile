import 'dart:io';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/utils/app_logger.dart';
import '../../authentication/models/auth_repository.dart';
import '../../bookings/models/booking_failure.dart';
import 'professional.dart';

final professionalsRepositoryProvider = Provider<ProfessionalsRepository>((ref) {
  return ProfessionalsRepository(ref.watch(supabaseClientProvider));
});

/// A provider's professionals. Row level security shows clients only the
/// active ones; every change goes through an RPC limited to the signed-in
/// provider's own team.
class ProfessionalsRepository {
  ProfessionalsRepository(this._client);

  final SupabaseClient _client;

  static const String photoBucket = 'professional-photos';
  static const _tag = 'ProfessionalsRepository';
  static const _uuid = Uuid();

  /// [providerId]'s professionals, the owner first.
  Future<List<Professional>> list(String providerId) async {
    final sw = Stopwatch()..start();
    try {
      final rows = await _client
          .from('professionals')
          .select(Professional.columns)
          .eq('provider_id', providerId)
          .order('is_owner', ascending: false)
          .order('created_at', ascending: true)
          .order('id', ascending: true);
      sw.stop();
      AppLogger.api('professionals.select', count: rows.length, duration: sw.elapsed);
      return [for (final row in rows) Professional.fromRow(row)];
    } catch (e, st) {
      AppLogger.e('Failed to load the professionals of $providerId', tag: _tag, error: e, stackTrace: st);
      rethrow;
    }
  }

  /// Adds [professional], or updates the one with its id, with their services
  /// and hours in one transaction. Safe to retry.
  Future<void> save(Professional professional) async {
    final sw = Stopwatch()..start();
    try {
      await _client.rpc('save_professional', params: {
        'p_id': professional.id,
        'p_name': professional.name,
        'p_title': professional.title,
        'p_photo_url': professional.photoUrl,
        'p_is_active': professional.isActive,
        'p_all_services': professional.allServices,
        'p_service_ids': professional.allServices ? const <String>[] : professional.serviceIds.toList(),
        'p_uses_salon_hours': professional.hours == null,
        'p_hours': professional.hours?.toJson(),
      });
      sw.stop();
      AppLogger.api('rpc.save_professional', endpoint: 'id=${professional.id}', duration: sw.elapsed);
    } catch (e, st) {
      throwBookingError(e, st, tag: _tag, action: 'Saving professional ${professional.id}');
    }
  }

  Future<void> delete(String id) async {
    try {
      await _client.rpc('delete_professional', params: {'p_id': id});
      AppLogger.i('Professional $id removed', tag: _tag);
    } catch (e, st) {
      throwBookingError(e, st, tag: _tag, action: 'Removing professional $id');
    }
  }

  /// Makes [professionalIds] the ones who do [serviceId], among those who
  /// don't do every service (who always do it).
  Future<void> setServiceProfessionals(String serviceId, Iterable<String> professionalIds) async {
    try {
      await _client.rpc('set_service_professionals', params: {
        'p_service_id': serviceId,
        'p_professional_ids': professionalIds.toList(),
      });
    } catch (e, st) {
      throwBookingError(e, st, tag: _tag, action: 'Setting who does service $serviceId');
    }
  }

  /// Compresses [file] and uploads it, returning its public URL. It isn't on
  /// anyone's card until [save] includes it.
  Future<String> uploadPhoto(String providerId, File file) async {
    final tempDir = await getTemporaryDirectory();
    final compressed = await FlutterImageCompress.compressAndGetFile(
      file.absolute.path,
      '${tempDir.path}/${_uuid.v4()}.jpg',
      quality: 80,
      minWidth: 640,
      minHeight: 640,
      format: CompressFormat.jpeg,
    );
    if (compressed == null) {
      AppLogger.e('Failed to compress a professional photo', tag: _tag);
      throw const BookingFailure(BookingFailureCode.photoUnusable);
    }

    final path = '$providerId/${_uuid.v4()}.jpg';
    final sw = Stopwatch()..start();
    try {
      await _client.storage.from(photoBucket).upload(
            path,
            File(compressed.path),
            fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false, cacheControl: '31536000'),
          );
      sw.stop();
      AppLogger.api('storage.upload $photoBucket', endpoint: path, duration: sw.elapsed);
      return _client.storage.from(photoBucket).getPublicUrl(path);
    } catch (e, st) {
      AppLogger.e('Failed to upload a professional photo', tag: _tag, error: e, stackTrace: st);
      rethrow;
    } finally {
      try {
        await File(compressed.path).delete();
      } catch (_) {
        // Temp file; the OS clears the cache directory eventually.
      }
    }
  }

  /// Deletes the file behind [url], if it's a professional's photo (the owner
  /// may be showing their profile photo). Best effort: a leftover file only
  /// costs storage.
  Future<void> deletePhoto(String? url) async {
    final path = photoPath(url);
    if (path == null) return;
    try {
      await _client.storage.from(photoBucket).remove([path]);
    } catch (e, st) {
      AppLogger.w('Failed to delete a professional photo', tag: _tag, error: e, stackTrace: st);
    }
  }

  /// `<uid>/<file>.jpg` from a public object URL, or null for anything else.
  static String? photoPath(String? url) {
    if (url == null) return null;
    const marker = '/storage/v1/object/public/$photoBucket/';
    final index = url.indexOf(marker);
    if (index < 0) return null;
    final path = url.substring(index + marker.length).split('?').first;
    return path.isEmpty ? null : Uri.decodeComponent(path);
  }
}
