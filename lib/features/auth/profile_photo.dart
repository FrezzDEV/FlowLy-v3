import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:path_provider/path_provider.dart';

Future<File> profilePhotoFile(String uid) async {
  final folder = await getApplicationSupportDirectory();
  final key = base64Url.encode(utf8.encode(uid));
  return File('${folder.path}/profile-$key.jpg');
}

String? googlePhoto(User user) {
  for (final profile in user.providerData) {
    final url = profile.photoURL?.trim();
    if (profile.providerId == 'google.com' &&
        url != null &&
        url.startsWith('https://')) {
      return url;
    }
  }
  return null;
}
