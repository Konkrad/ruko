package com.sheero.ruko

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        CameraCopier(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        PhotoPreview(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        VideoTrimmer(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }
}
