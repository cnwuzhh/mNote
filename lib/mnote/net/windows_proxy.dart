import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'package:saber/mnote/net/net.dart';

// WinHTTP (winhttp.dll): the Windows proxy settings of the current user and
// PAC / WPAD evaluation. Only called on Windows, in a background isolate
// (PAC evaluation can take seconds).

final class _IeProxyConfig extends Struct {
  @Int32()
  external int fAutoDetect;
  external Pointer<Utf16> lpszAutoConfigUrl;
  external Pointer<Utf16> lpszProxy;
  external Pointer<Utf16> lpszProxyBypass;
}

final class _AutoProxyOptions extends Struct {
  @Uint32()
  external int dwFlags;
  @Uint32()
  external int dwAutoDetectFlags;
  external Pointer<Utf16> lpszAutoConfigUrl;
  external Pointer<Void> lpvReserved;
  @Uint32()
  external int dwReserved;
  @Int32()
  external int fAutoLogonIfChallenged;
}

final class _ProxyInfo extends Struct {
  @Uint32()
  external int dwAccessType;
  external Pointer<Utf16> lpszProxy;
  external Pointer<Utf16> lpszProxyBypass;
}

const _autoDetect = 0x1; // WINHTTP_AUTOPROXY_AUTO_DETECT
const _configUrl = 0x2; // WINHTTP_AUTOPROXY_CONFIG_URL
const _detectDhcp = 0x1, _detectDnsA = 0x2;
const _accessNoProxy = 1; // WINHTTP_ACCESS_TYPE_NO_PROXY
const _accessNamedProxy = 3; // WINHTTP_ACCESS_TYPE_NAMED_PROXY

/// The proxy Windows would use for [url], as a Dart proxy string, or null
/// when Windows has no proxy configured (then environment variables apply).
Future<String?> windowsProxyFor(Uri url) =>
    Isolate.run(() => _resolve(url.toString()));

String? _resolve(String urlText) {
  final url = Uri.parse(urlText);
  final winhttp = DynamicLibrary.open('winhttp.dll');
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final getIe = winhttp
      .lookupFunction<
        Int32 Function(Pointer<_IeProxyConfig>),
        int Function(Pointer<_IeProxyConfig>)
      >('WinHttpGetIEProxyConfigForCurrentUser');
  final open = winhttp
      .lookupFunction<
        Pointer<Void> Function(
          Pointer<Utf16>,
          Uint32,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Uint32,
        ),
        Pointer<Void> Function(
          Pointer<Utf16>,
          int,
          Pointer<Utf16>,
          Pointer<Utf16>,
          int,
        )
      >('WinHttpOpen');
  final getForUrl = winhttp
      .lookupFunction<
        Int32 Function(
          Pointer<Void>,
          Pointer<Utf16>,
          Pointer<_AutoProxyOptions>,
          Pointer<_ProxyInfo>,
        ),
        int Function(
          Pointer<Void>,
          Pointer<Utf16>,
          Pointer<_AutoProxyOptions>,
          Pointer<_ProxyInfo>,
        )
      >('WinHttpGetProxyForUrl');
  final close = winhttp
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('WinHttpCloseHandle');
  final globalFree = kernel32
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('GlobalFree');

  String? take(Pointer<Utf16> p) {
    if (p == nullptr) return null;
    final s = p.toDartString();
    globalFree(p.cast());
    return s.trim().isEmpty ? null : s;
  }

  final ie = calloc<_IeProxyConfig>();
  try {
    if (getIe(ie) == 0) return null;
    final autoDetect = ie.ref.fAutoDetect != 0;
    final pacUrl = take(ie.ref.lpszAutoConfigUrl);
    final staticProxy = take(ie.ref.lpszProxy);
    final bypass = take(ie.ref.lpszProxyBypass);

    // PAC / WPAD first: that is what Windows itself does.
    if (autoDetect || pacUrl != null) {
      final agent = 'mNote'.toNativeUtf16();
      final session = open(agent, _accessNoProxy, nullptr, nullptr, 0);
      calloc.free(agent);
      if (session != nullptr) {
        final opts = calloc<_AutoProxyOptions>();
        final info = calloc<_ProxyInfo>();
        final target = urlText.toNativeUtf16();
        final pac = pacUrl?.toNativeUtf16();
        try {
          opts.ref
            ..dwFlags =
                (pac != null ? _configUrl : 0) | (autoDetect ? _autoDetect : 0)
            ..dwAutoDetectFlags = autoDetect ? (_detectDhcp | _detectDnsA) : 0
            ..lpszAutoConfigUrl = pac ?? nullptr
            ..fAutoLogonIfChallenged = 1;
          if (getForUrl(session, target, opts, info) != 0) {
            final list = take(info.ref.lpszProxy);
            take(info.ref.lpszProxyBypass);
            if (info.ref.dwAccessType == _accessNamedProxy && list != null)
              return proxyListToDart(list, url);
            return 'DIRECT';
          }
        } finally {
          calloc
            ..free(opts)
            ..free(info)
            ..free(target);
          if (pac != null) calloc.free(pac);
          close(session);
        }
      }
    }
    if (staticProxy != null) {
      if (bypass != null && bypassMatches(bypass, url.host)) return 'DIRECT';
      return proxyListToDart(staticProxy, url);
    }
    return null;
  } finally {
    calloc.free(ie);
  }
}
