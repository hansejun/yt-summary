#!/usr/bin/env ruby
# frozen_string_literal: true
#
# Runner.xcodeproj 에 ShareExtension 타깃을 추가한다 (멱등: 이미 있으면 설정만 갱신).
# 사용: cd app/ios && ruby scripts/add_share_extension.rb
require 'xcodeproj'

IOS_DIR   = File.expand_path('..', __dir__)
PROJ_PATH = File.join(IOS_DIR, 'Runner.xcodeproj')
NAME      = 'ShareExtension'
SOURCES   = %w[ShareCore.swift ShareViewModel.swift ShareView.swift ShareViewController.swift].freeze

project = Xcodeproj::Project.open(PROJ_PATH)
runner  = project.targets.find { |t| t.name == 'Runner' } or abort 'Runner 타깃이 없습니다'
runner_bundle_id = runner.build_configurations.first.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] or abort 'Runner 번들 ID 없음'

# 1) 그룹 + 파일 참조
group = project.main_group.children.find { |c| c.display_name == NAME } ||
        project.main_group.new_group(NAME, NAME)
file_refs = SOURCES.map { |f| group.files.find { |r| r.path == f } || group.new_file(f) }
group.files.find { |r| r.path == 'Info.plist' } || group.new_file('Info.plist')

# 2) 타깃 생성
target = project.targets.find { |t| t.name == NAME }
unless target
  target = project.new_target(:app_extension, NAME, :ios, '16.0', project.products_group, :swift)
  puts "타깃 생성: #{NAME}"
end

# 3) 소스 등록
existing = target.source_build_phase.files_references
file_refs.each { |r| target.source_build_phase.add_file_reference(r) unless existing.include?(r) }

# 4) 빌드 설정 (Debug/Release/Profile 전부)
target.build_configurations.each do |config|
  s = config.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER']        = "#{runner_bundle_id}.#{NAME}"
  s['PRODUCT_NAME']                     = '$(TARGET_NAME)'
  s['INFOPLIST_FILE']                   = "#{NAME}/Info.plist"
  s['GENERATE_INFOPLIST_FILE']          = 'NO'
  s['IPHONEOS_DEPLOYMENT_TARGET']       = '16.0'
  s['SWIFT_VERSION']                    = '5.0'
  s['TARGETED_DEVICE_FAMILY']           = '1'
  s['CODE_SIGN_STYLE']                  = 'Automatic'
  s['SKIP_INSTALL']                     = 'YES'
  s['APPLICATION_EXTENSION_API_ONLY']   = 'YES'
  s['MARKETING_VERSION']                = '1.0.0'
  s['CURRENT_PROJECT_VERSION']          = '1'
  s['LD_RUNPATH_SEARCH_PATHS']          = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['SWIFT_OPTIMIZATION_LEVEL']         = config.name == 'Debug' ? '-Onone' : '-O'
  s['CLANG_ENABLE_MODULES']             = 'YES'
  s['SDKROOT']                          = 'iphoneos'
  s['SUPPORTED_PLATFORMS']              = 'iphoneos iphonesimulator'
  s['CODE_SIGN_IDENTITY[sdk=iphoneos*]'] = 'iPhone Developer'
  # 에셋 카탈로그를 쓰지 않으므로 actool 이슈와 무관
end

# 5) Runner: 의존성 + 임베드 단계
runner.add_dependency(target) unless runner.dependencies.any? { |d| d.target == target }

embed = runner.copy_files_build_phases.find { |p| p.name == 'Embed Foundation Extensions' }
unless embed
  embed = project.new(Xcodeproj::Project::Object::PBXCopyFilesBuildPhase)
  embed.name = 'Embed Foundation Extensions'
  embed.symbol_dst_subfolder_spec = :plug_ins
  # Flutter 의 "Thin Binary" 스크립트 앞에 둬야 빌드 순환 의존이 생기지 않는다
  thin_idx = runner.build_phases.index { |p| p.respond_to?(:name) && p.name == 'Thin Binary' } || runner.build_phases.size
  runner.build_phases.insert(thin_idx, embed)
end
unless embed.files_references.include?(target.product_reference)
  bf = embed.add_file_reference(target.product_reference, true)
  bf.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
end

project.save
puts '완료'
