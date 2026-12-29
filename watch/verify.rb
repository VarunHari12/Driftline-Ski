require 'xcodeproj'
require 'yaml'
Dir.chdir File.expand_path('..', __dir__)
p = Xcodeproj::Project.open('ios/Runner.xcodeproj')
phone = p.targets.detect { |t| t.name == 'Runner' }
w = p.targets.detect { |t| t.name == 'DriftWrist' }
raise 'missing dependency' unless phone.dependencies.count { |d| d.target == w } == 1
embed = phone.copy_files_build_phases.select { |q| q.name == 'Embed Watch Content' }
raise 'missing embed' unless embed.length == 1 && embed.first.files_references == [w.product_reference] && embed.first.dst_path.end_with?('/Watch')
raise 'missing source or icon' unless (w.source_build_phase.files_references+w.resources_build_phase.files_references).map(&:real_path).all?(&:exist?) && File.exist?('watch/Assets.xcassets/AppIcon.appiconset/icon.png')
version,number = YAML.safe_load(File.read('pubspec.yaml'))['version'].split('+')
raise 'configurations' unless w.build_configurations.map(&:name).sort == %w[Debug Profile Release]
w.build_configurations.each do |c|
  s = c.build_settings
  i = phone.build_configurations.detect { |k| k.name==c.name }.build_settings
  raise 'ID mismatch' unless s['INFOPLIST_KEY_WKCompanionAppBundleIdentifier']==i['PRODUCT_BUNDLE_IDENTIFIER'] && s['PRODUCT_BUNDLE_IDENTIFIER']==i['PRODUCT_BUNDLE_IDENTIFIER']+'.watchkitapp'
  raise 'team mismatch' unless s['DEVELOPMENT_TEAM']==i['DEVELOPMENT_TEAM']
  raise 'version mismatch' unless s['MARKETING_VERSION']==ENV.fetch('WATCH_VERSION',version) && s['CURRENT_PROJECT_VERSION']==ENV.fetch('BUILD_NUMBER',number)
end
puts 'Watch embedding, target IDs, versions, team and sources OK'
