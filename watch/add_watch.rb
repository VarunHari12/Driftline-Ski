# Run from the root of a dedicated checkout for the paired build only.
require 'xcodeproj'
require 'yaml'
Dir.chdir File.expand_path('..', __dir__)
project = Xcodeproj::Project.open('ios/Runner.xcodeproj')
phone = project.targets.find { |target| target.name == 'Runner' }
version, build = YAML.safe_load(File.read('pubspec.yaml')).fetch('version').split('+')
version = ENV.fetch('WATCH_VERSION',version)
build = ENV.fetch('BUILD_NUMBER',build)
abort 'Version/build missing' unless version && build
watch = project.targets.find { |target| target.name == 'DriftWrist' }
unless watch
  watch = project.new_target(:application, 'DriftWrist', :watchos, '10.0')
  # The gem adds a version-pinned SDK path. Swift imports auto-link Foundation.
  watch.frameworks_build_phase.files.to_a.each do |file|
    ref = file.file_ref
    file.remove_from_project
    ref.remove_from_project if ref && ref.path.end_with?('/Foundation.framework')
  end
  group = project.main_group.new_group('DriftWrist', '../watch')
  watch.source_build_phase.add_file_reference(group.new_file('DriftWrist.swift'))
  watch.resources_build_phase.add_file_reference(group.new_file('Assets.xcassets'))
  phone.add_dependency(watch)
  phase = phone.new_copy_files_build_phase('Embed Watch Content')
  phase.dst_subfolder_spec = '16'
  phase.dst_path = '$(CONTENTS_FOLDER_PATH)/Watch'
  phase.add_file_reference(watch.product_reference).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
  # Embed before Flutter's script that scans the built bundle.
  phases = phone.build_phases
  index = phases.index { |p| p.display_name == 'Thin Binary' }
  phases.move(phase,index) if index
end
watch.build_configurations.each do |configuration|
  original = phone.build_configurations.find { |c| c.name == configuration.name }.build_settings
  identifier = ENV.fetch('PHONE_ID',original.fetch('PRODUCT_BUNDLE_IDENTIFIER'))
  team = ENV.fetch('TEAM_ID',original['DEVELOPMENT_TEAM'] || '')
  original.merge!({'PRODUCT_BUNDLE_IDENTIFIER'=>identifier,'DEVELOPMENT_TEAM'=>team,'CODE_SIGN_STYLE'=>'Automatic'})
  configuration.build_settings.delete('ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME')
  configuration.build_settings.merge!({
    'SDKROOT'=>'watchos', 'SUPPORTED_PLATFORMS'=>'watchos watchsimulator',
    'WATCHOS_DEPLOYMENT_TARGET'=>'10.0', 'TARGETED_DEVICE_FAMILY'=>'4',
    'SKIP_INSTALL'=>'YES','GENERATE_INFOPLIST_FILE'=>'YES',
    'INFOPLIST_KEY_WKCompanionAppBundleIdentifier'=>identifier,
    'INFOPLIST_KEY_CFBundleDisplayName'=>'Driftline','INFOPLIST_KEY_WKApplication'=>'YES',
    'INFOPLIST_KEY_WKRunsIndependentlyOfCompanionApp'=>'NO',
    'ASSETCATALOG_COMPILER_APPICON_NAME'=>'AppIcon','PRODUCT_NAME'=>'$(TARGET_NAME)',
    'PRODUCT_BUNDLE_IDENTIFIER'=>identifier+'.watchkitapp',
    'SWIFT_VERSION'=>'5.0','MARKETING_VERSION'=>version,'CURRENT_PROJECT_VERSION'=>build,
    'CODE_SIGN_STYLE'=>'Automatic','DEVELOPMENT_TEAM'=>team
  })
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.configure_with_targets(watch, nil, launch_target: true)
scheme.save_as(project.path,watch.name,true)
puts "DriftWrist #{version} (#{build}) • paired with #{phone.build_configurations.first.build_settings['PRODUCT_BUNDLE_IDENTIFIER']}"
