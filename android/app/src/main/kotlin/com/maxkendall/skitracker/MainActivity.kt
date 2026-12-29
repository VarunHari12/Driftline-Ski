package com.maxkendall.skitracker

import io.flutter.embedding.android.FlutterFragmentActivity

// A fragment activity, not the plain FlutterActivity: Health Connect's
// permission screen can only be opened from one.
class MainActivity : FlutterFragmentActivity() {
    private var movie: RideMovie? = null
    override fun configureFlutterEngine(engine: io.flutter.embedding.engine.FlutterEngine) {
        super.configureFlutterEngine(engine)
        movie = RideMovie(engine.dartExecutor.binaryMessenger, cacheDir)
    }
    override fun cleanUpFlutterEngine(engine: io.flutter.embedding.engine.FlutterEngine) {
        movie?.dispose()
        movie = null
        super.cleanUpFlutterEngine(engine)
    }
}
