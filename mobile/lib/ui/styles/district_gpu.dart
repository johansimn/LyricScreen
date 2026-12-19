import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

import 'district_geography.dart';
import 'mac_kit.dart';

/// Japan Map's buildings drawn the way the Mac draws them (DistrictRelief.swift): whole faces
/// against a depth buffer at 4x MSAA, through Flutter GPU, with the Mac's projection and depth.
///
/// Flutter GPU needs Impeller and the app's opt-in (FLTEnableFlutterGPU on iOS, the
/// EnableFlutterGPU meta-data on Android, `set_enable_flutter_gpu` on Windows and Linux). Where
/// it is missing, [start] returns null and the painter's path in [DistrictRelief] stands in.
class DistrictGpu {
  DistrictGpu._(this._context, this._pipeline, this._frameInfo, this._mesh, this._vertexCount);

  /// Built by tool/build_gpu_shaders.sh from gpu/district_city.{vert,frag}.
  static const asset = 'assets/district/district_city.shaderbundle';

  /// The Mac's depth scale: depth = 0.5 - (distance toward the viewer) / 26000.
  static const depthRange = 26000.0;

  static bool _unavailable = false;

  final gpu.GpuContext _context;
  final gpu.RenderPipeline _pipeline;
  final gpu.UniformSlot _frameInfo;
  final gpu.DeviceBuffer _mesh;
  final int _vertexCount;

  // Three resolve targets in turn, so a frame still on its way to the screen is never drawn over.
  final _resolve = <gpu.Texture>[];
  gpu.Texture? _msaa, _depth;
  int _width = 0, _height = 0, _next = 0;
  ui.Image? _image;
  List<double>? _cameraKey;

  /// Loads the shaders and uploads [volumes]' mesh; calls [ready] when done. Null at once when
  /// Flutter GPU is unavailable.
  static Future<DistrictGpu?>? start(DistrictVolumes volumes, void Function() ready) {
    if (_unavailable || volumes.mesh.isEmpty) return null;
    final gpu.GpuContext context;
    try {
      context = gpu.gpuContext;
    } catch (_) {
      _unavailable = true;
      return null;
    }
    return () async {
      try {
        final library = await gpu.ShaderLibrary.fromAsset(asset);
        final vertex = library?['DistrictCityVertex'], fragment = library?['DistrictCityFragment'];
        if (vertex == null || fragment == null) throw StateError('missing shaders');
        final pipeline = context.createRenderPipeline(vertex, fragment);
        final mesh = context.createDeviceBufferWithCopy(ByteData.sublistView(volumes.mesh));
        final renderer = DistrictGpu._(context, pipeline, vertex.getUniformSlot('FrameInfo'), mesh, volumes.mesh.length ~/ 7);
        ready();
        return renderer;
      } catch (_) {
        _unavailable = true;
        return null;
      }
    }();
  }

  /// The buildings under [cam] at [pixelRatio] device pixels a point, or null if this frame
  /// could not be drawn.
  ui.Image? render(DistrictCamera cam, double pixelRatio) {
    final scale = math.min(pixelRatio, 4096 / math.max(1.0, math.max(cam.size.width, cam.size.height)));
    final w = math.max(1, (cam.size.width * scale).round()), h = math.max(1, (cam.size.height * scale).round());
    final key = [cam.center.dx, cam.center.dy, cam.zoom, cam.angle, cam.pitch, w.toDouble(), h.toDouble()];
    final last = _cameraKey;
    if (_image != null && last != null && Iterable<int>.generate(key.length).every((k) => last[k] == key[k])) return _image;
    try {
      if (w != _width || h != _height) _allocate(w, h);
      final resolve = _resolve[_next];
      _next = (_next + 1) % _resolve.length;
      final uniform = _context.createDeviceBufferWithCopy(ByteData.sublistView(mvp(cam)));
      final msaa = _msaa;
      final commands = _context.createCommandBuffer();
      final pass = commands.createRenderPass(gpu.RenderTarget.singleColor(
        msaa == null
            ? gpu.ColorAttachment(texture: resolve)
            : gpu.ColorAttachment(texture: msaa, resolveTexture: resolve, storeAction: gpu.StoreAction.multisampleResolve),
        depthStencilAttachment: gpu.DepthStencilAttachment(texture: _depth!, depthClearValue: 1.0),
      ));
      pass
        ..bindPipeline(_pipeline)
        ..setColorBlendEnable(false)
        ..setCullMode(gpu.CullMode.none)
        ..setDepthWriteEnable(true)
        ..setDepthCompareOperation(gpu.CompareFunction.lessEqual)
        ..bindVertexBuffer(gpu.BufferView(_mesh, offsetInBytes: 0, lengthInBytes: _mesh.sizeInBytes))
        ..bindUniform(_frameInfo, gpu.BufferView(uniform, offsetInBytes: 0, lengthInBytes: uniform.sizeInBytes))
        ..draw(_vertexCount);
      commands.submit();
      _image?.dispose();
      _image = resolve.asImage();
      _cameraKey = key;
      return _image;
    } catch (_) {
      return null;
    }
  }

  void _allocate(int w, int h) {
    final color = _context.defaultColorFormat, depth = _context.defaultDepthStencilFormat;
    final samples = _context.doesSupportOffscreenMSAA ? 4 : 1;
    _resolve
      ..clear()
      ..addAll([
        for (var i = 0; i < 3; i++)
          _context.createTexture(gpu.StorageMode.devicePrivate, w, h, format: color, enableRenderTargetUsage: true, enableShaderReadUsage: true),
      ]);
    _msaa = samples == 1
        ? null
        : _context.createTexture(gpu.StorageMode.deviceTransient, w, h,
            sampleCount: samples, format: color, enableRenderTargetUsage: true, enableShaderReadUsage: false);
    _depth = _context.createTexture(gpu.StorageMode.deviceTransient, w, h,
        sampleCount: samples, format: depth, enableRenderTargetUsage: true, enableShaderReadUsage: false);
    _width = w;
    _height = h;
    _image?.dispose();
    _image = null;
  }

  /// The camera as a clip-space matrix (column-major): DistrictCamera's projection for x and y,
  /// and the Mac's depth, 0.5 - (distance toward the viewer) / 26000, nearer being smaller.
  @visibleForTesting
  static Float32List mvp(DistrictCamera cam) {
    final c = cam.cosA, s = cam.sinA, p = cam.pitch, w = cam.altitudeScale;
    final kx = 2 * cam.zoom / cam.size.width, ky = 2 * cam.zoom / cam.size.height;
    final cx = cam.center.dx, cy = cam.center.dy;
    const d = depthRange;
    // Rows: ndc x, ndc y (up), depth.
    final r0 = [kx * c, -kx * s, 0.0, -kx * (c * cx - s * cy)];
    final r1 = [-ky * p * s, -ky * p * c, ky * w, ky * p * (s * cx + c * cy)];
    final r2 = [-w * s / d, -w * c / d, -p / d, 0.5 + w * (s * cx + c * cy) / d];
    return Float32List.fromList([
      for (var col = 0; col < 4; col++) ...[r0[col], r1[col], r2[col], col == 3 ? 1.0 : 0.0],
    ]);
  }

  /// Bumps the stage once the renderer is ready, so the next frame uses it.
  static void repaint() => GlyphSampler.revision.value++;
}
