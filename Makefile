.PHONY: public-apk setup setup-dev ensure-fvm get doppler-check doppler-login secrets-print update-flutter format fmt format-check analyze analytics-gen analytics-guard analytics-check firestore-guard rules-test no-dynamic-guard no-shape-parse-guard guard-test env-guard system-ui-guard design-tokens-check design-lint design-lint-baseline design-lint-test docs-paths-check secrets-guard version-sync version-guard file-gen pigeon-gen run build build-aab release-android release-ios patch patch-list patch-promote patch-rollback ensure-shorebird size-android sentry-size-upload attach ios-setup build-ios build-ipa ci test cloudflare-worker-check find-unused find-unused-html find-unused-ci gradle-reset functions-env functions-secrets-sync functions-deploy deploy-drift hooks repo-assets-check store-listings-check

DART_FORMAT_LINE_LENGTH ?= 120
DART_FORMAT_PATHS ?= lib test
TEST_TOTAL_SHARDS ?= 2
TEST_SHARD_INDEX ?= 0
QA_RENDER_TARGET ?= $(wildcard test/qa_render/*_render.dart)
QA_RENDER_FLAGS ?=
DEVICE ?=
RUN_ARGS ?=
BUILD_ARGS ?=
IOS_BUILD_ARGS ?=
APP_SIZE_TARGET_PLATFORM ?= android-arm64
FIREBASE_RUN_ARG ?= $(shell [ -f android/app/google-services.json ] && echo "" || echo "--dart-define=SKIP_FIREBASE_INIT=true")
DOPPLER_PROJECT ?= prism
DOPPLER_CONFIG ?= dev
DOPPLER_REQUIRED ?= true
DOPPLER_ARGS = --project $(DOPPLER_PROJECT) --config $(DOPPLER_CONFIG)
DOPPLER_FLUTTER = python3 tool/flutter_with_doppler.py
export DOPPLER_PROJECT DOPPLER_CONFIG
SENTRY_SIZE_AAB ?= build/app/outputs/bundle/release/app-release.aab
SENTRY_ENV ?=
SENTRY_RELEASE ?=
SENTRY_DIST ?=
SENTRY_ENABLED ?=
SENTRY_UPLOAD ?= true
SENTRY_DOPPLER_CONFIG ?= prd
export SENTRY_DSN SENTRY_ENV SENTRY_RELEASE SENTRY_DIST SENTRY_ENABLED
SHOREBIRD ?= shorebird
FLUTTER_PIN = $(shell python3 -c 'import json; print(json.load(open(".fvmrc"))["flutter"])')
PLATFORM ?=
RELEASE_VERSION ?=
PATCH_NUMBER ?=
TRACK ?= staging
PATCH_ARGS ?=
ALLOW_STORAGE_CHANGES ?=
ANDROID_JAVA_HOME ?= $(or $(JAVA_HOME),$(shell /usr/libexec/java_home -v 21 2>/dev/null),$(shell [ ! -d '/Applications/Android Studio.app/Contents/jbr/Contents/Home' ] || printf '%s' '/Applications/Android Studio.app/Contents/jbr/Contents/Home'))
ifeq ($(OS),Windows_NT)
  GRADLE_USER_HOME_DIR ?= $(or $(GRADLE_USER_HOME),$(HOME)/.gradle-prism)
else
  # Shared by all worktrees: one copy of the dependencies, and one Gradle daemon instead of one for each worktree.
  GRADLE_USER_HOME_DIR ?= $(or $(GRADLE_USER_HOME),$(HOME)/.gradle)
endif
GRADLE_USER_HOME_DIR_POSIX := $(subst \,/,$(GRADLE_USER_HOME_DIR))
GRADLE_VERSION = $(shell sed -nE 's/^distributionUrl=.*gradle-([^/]+)-(bin|all)\.zip.*/\1/p' android/gradle/wrapper/gradle-wrapper.properties)
GRADLE_COMMON_OPTS ?= -Dorg.gradle.vfs.watch=false
FIREBASE_PROJECT ?= prism-wallpapers
FIREBASE_ACCOUNT ?=
FIREBASE_ARGS = --project $(FIREBASE_PROJECT) $(if $(FIREBASE_ACCOUNT),--account $(FIREBASE_ACCOUNT),)
FUNCTIONS_DOPPLER_CONFIG ?= prd
FUNCTIONS_SECRETS ?= GH_TOKEN REVENUECAT_SECRET_KEY REVENUECAT_WEBHOOK_AUTH REVENUECAT_WEBHOOK_SIGNING_SECRET STUDIO_SECRET TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID FAL_API_KEY R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY
# Production keeps sandbox coin pack purchases off. The sandbox proof deploy passes COIN_PACKS_ALLOW_SANDBOX=true.
ifeq ($(origin COIN_PACKS_ALLOW_SANDBOX),command line)
override COIN_PACKS_ALLOW_SANDBOX := $(value COIN_PACKS_ALLOW_SANDBOX)
else
override COIN_PACKS_ALLOW_SANDBOX := false
endif
export COIN_PACKS_ALLOW_SANDBOX
FUNCTIONS_ENV_KEYS ?= GH_USERNAME GH_REPO_WALLS GH_REPO_SETUPS R2_ACCOUNT_ID R2_PRIVATE_BUCKET R2_PREVIEW_BUCKET R2_PREVIEW_BASE_URL \
	REWARDED_AD_ENABLED REWARDED_AD_ANDROID_UNIT_ID REWARDED_AD_IOS_UNIT_ID REWARDED_AD_GOOGLE_REWARD_TYPE REWARDED_AD_GOOGLE_REWARD_AMOUNT

# Ensure POSIX shell recipes work when running make from PowerShell/cmd on Windows.
ifeq ($(OS),Windows_NT)
  ifneq ($(wildcard C:/Progra~1/Git/bin/bash.exe),)
    SHELL := C:/Progra~1/Git/bin/bash.exe
  else ifneq ($(wildcard C:/Program Files/Git/bin/bash.exe),)
    SHELL := C:/Program Files/Git/bin/bash.exe
  else ifneq ($(wildcard C:/msys64/usr/bin/bash.exe),)
    SHELL := C:/msys64/usr/bin/bash.exe
  else
    SHELL := bash
  endif
  MAKESHELL := $(SHELL)
  .SHELLFLAGS := -lc
  GRADLE_COMMON_OPTS += -Dorg.gradle.daemon=false
endif

# CI support: when CI=true, use plain flutter/dart instead of fvm-prefixed
ifeq ($(CI),true)
  FLUTTER := flutter
  DART := dart
  DARTGO := sh tool/dartgo.sh
  ANALYZE_FLAGS := --no-fatal-infos
  # flutter test defaults to half the cores; the CI runner is otherwise idle.
  TEST_FLAGS := --concurrency=$(shell getconf _NPROCESSORS_ONLN)
  HEAVY :=
else
  # One heavy command at a time on this machine, across all worktrees. PRISM_HEAVY=0 turns it off.
  HEAVY := python3 tool/heavy.py --
  FLUTTER := fvm flutter
  DART := fvm dart
  # A faster flutter test and dart format.
  DARTGO := fvm exec sh tool/dartgo.sh
  # The default, half the cores, fills the memory next to other sessions.
  TEST_FLAGS ?= --concurrency=4
  # Same as hosted CI. Info-level findings do not fail the gate.
  ANALYZE_FLAGS := --no-fatal-infos
endif

setup: ensure-fvm
	@echo "Installing Flutter SDK from .fvmrc..."
	@fvm install
	@echo "Linking project SDK..."
	@fvm use --force
	@$(FLUTTER) --version
	@$(FLUTTER) pub get
	@if [ "$$(uname -s)" = "Darwin" ]; then $(MAKE) ios-setup; fi
	@echo "Setup complete. For full local setup with secrets, run: make setup-dev"

hooks:
	@git config core.hooksPath .githooks
	@echo "Git hooks enabled (.githooks)."

setup-dev: ensure-fvm doppler-check
	@$(MAKE) get
	@if [ "$$(uname -s)" = "Darwin" ]; then $(MAKE) ios-setup; fi
	@echo "Developer setup complete. Next step: make run"

get: ensure-fvm
	@$(FLUTTER) pub get
	@# Keep the analyzer plugin's package config current before parallel readers run in CI.
	@if [ -d packages/prism_lint ]; then (cd packages/prism_lint && $(DART) pub get >/dev/null); fi
	@# A fresh checkout has no lib/firebase_options.dart (ignored by git). Tests and analysis need at least the stub.
	@if [ -d lib ] && [ ! -f lib/firebase_options.dart ] && [ -x tool/write_firebase_options_stub.sh ]; then tool/write_firebase_options_stub.sh; fi

doppler-check:
	@DOPPLER_PROJECT=$(DOPPLER_PROJECT) DOPPLER_CONFIG=$(DOPPLER_CONFIG) DOPPLER_REQUIRED=$(DOPPLER_REQUIRED) ./tool/doppler_check.sh

doppler-login:
	@DOPPLER_PROJECT=$(DOPPLER_PROJECT) DOPPLER_CONFIG=$(DOPPLER_CONFIG) ./tool/doppler_setup_local.sh

secrets-print:
	@doppler secrets --only-names $(DOPPLER_ARGS) 2>/dev/null || { echo "Could not list Doppler secret names"; exit 1; }

format: ensure-fvm
	@$(DARTGO) format --line-length $(DART_FORMAT_LINE_LENGTH) $(DART_FORMAT_PATHS)

fmt: format

format-check: ensure-fvm
	@$(DARTGO) format --line-length $(DART_FORMAT_LINE_LENGTH) --set-exit-if-changed -o none $(DART_FORMAT_PATHS)

analyze: ensure-fvm env-guard
	@$(FLUTTER) analyze --no-pub $(ANALYZE_FLAGS)

.PHONY: l10n-gen l10n-check l10n-gen-check l10n-audit-check
l10n-gen: get
	@$(FLUTTER) gen-l10n

l10n-check: l10n-gen-check l10n-audit-check
	@$(FLUTTER) test --no-pub tool/l10n_audit_test.dart

l10n-gen-check: ensure-fvm
	@python3 tool/check_l10n.py
	@$(FLUTTER) gen-l10n
	@git diff --exit-code -- lib/l10n/generated

l10n-audit-check: ensure-fvm
	@$(DART) run tool/l10n_audit.dart --check --summary

analytics-gen: ensure-fvm
	@$(DART) run tool/generate_analytics_schema.dart
	@$(DART) format --line-length $(DART_FORMAT_LINE_LENGTH) lib/core/analytics/events/generated/analytics_events.g.dart

analytics-guard:
	@./tool/analytics_raw_usage_guard.sh

.PHONY: analytics-schema-check
analytics-check: analytics-schema-check
	@$(FLUTTER) test --no-pub test/core/analytics/analytics_schema_contract_test.dart

# The full Flutter suite owns the contract test in CI. Keep the generator check separate.
analytics-schema-check: get analytics-guard
	@$(DART) run tool/generate_analytics_schema.dart
	@$(DART) format --line-length $(DART_FORMAT_LINE_LENGTH) lib/core/analytics/events/generated/analytics_events.g.dart
	@git diff --exit-code -- lib/core/analytics/events/generated/analytics_events.g.dart

firestore-guard:
	@./tool/firestore_guard.sh

no-dynamic-guard:
	@./tool/no_dynamic_guard.sh

rules-test: ## Run the Firestore rules smoke test on the emulator (needs Java)
	@firebase emulators:exec --only firestore --project demo-prism "node tool/firestore_rules_smoke.mjs"

no-shape-parse-guard:
	@./tool/no_shape_parse_guard.sh

guard-test:
	@bash tool/search_guard_test.sh
	@MAKEFLAGS= STATIC_EXTRA= python3 -m unittest tool.release_tools_test tool.release_workflows_test tool.ios_ci_signing_test tool.app_size_workflow_test tool.ci_workflow_test tool.shorebird_ota_test tool.public_apk_test tool.deploy_drift_test tool.contract_checks_test tool.docs_paths_check_test tool.pre_push_hook_test tool.dartgo_test tool.heavy_test tool.check_store_listings_test
	@node --test tool/ai_style_samples.test.mjs tool/shared_folders_qa.test.mjs

.PHONY: notification-contract-fixture-test
notification-contract-fixture-test: ensure-fvm
	@FLUTTER="$(FLUTTER)" python3 tool/notification_contract_fixture_test.py

env-guard: system-ui-guard
	@./tool/env_define_guard.sh

system-ui-guard:
	@bash ./tool/system_ui_guard.sh

# The generated tokens must match design/tokens.json.
design-tokens-check:
	@python3 design/build.py --check

# The rules of packages/prism_lint, with a per-file baseline that only shrinks. The same rules show in the editor.
design-lint: ensure-fvm
	@if [ ! -f packages/prism_lint/.dart_tool/package_config.json ] || [ packages/prism_lint/pubspec.yaml -nt packages/prism_lint/.dart_tool/package_config.json ]; then (cd packages/prism_lint && $(DART) pub get >/dev/null); fi
	@$(DART) run packages/prism_lint/bin/prism_lint.dart $(DESIGN_LINT_FLAGS)

design-lint-baseline:
	@$(MAKE) --no-print-directory design-lint DESIGN_LINT_FLAGS=--update-baseline

# Tests of the lint rules. The tests of packages/prism_design are in test/design_system, with the versions the app ships.
design-lint-test: ensure-fvm
	@if [ ! -f packages/prism_lint/.dart_tool/package_config.json ] || [ packages/prism_lint/pubspec.yaml -nt packages/prism_lint/.dart_tool/package_config.json ]; then (cd packages/prism_lint && $(DART) pub get >/dev/null); fi
	@cd packages/prism_lint && $(DART) test

# Every repo path that an agent doc names must exist, so a doc cannot go stale in silence.
docs-paths-check:
	@python3 tool/docs_paths_check.py

secrets-guard:
	@./tool/doppler_guard.sh

version-sync:
	@python3 tool/sync_app_version.py

version-guard:
	@python3 tool/sync_app_version.py --check

file-gen: ensure-fvm
	@$(DART) run build_runner build --delete-conflicting-outputs
	make format

pigeon-gen: ensure-fvm
	@./tool/generate_pigeon.sh

run: ensure-fvm doppler-check
	@if [ -n "$(ANDROID_JAVA_HOME)" ]; then \
		export JAVA_HOME="$(ANDROID_JAVA_HOME)"; \
		export PATH="$$JAVA_HOME/bin:$$PATH"; \
		$(FLUTTER) config --jdk-dir "$$JAVA_HOME" >/dev/null; \
	fi; \
	export GRADLE_OPTS="$$GRADLE_OPTS $(GRADLE_COMMON_OPTS)"; \
	export GRADLE_USER_HOME="$(GRADLE_USER_HOME_DIR_POSIX)"; \
	mkdir -p "$(GRADLE_USER_HOME_DIR_POSIX)"; \
	if [ -n "$(DEVICE)" ]; then \
		$(DOPPLER_FLUTTER) -- $(FLUTTER) run -d "$(DEVICE)" $(FIREBASE_RUN_ARG) $(RUN_ARGS); \
	else \
		$(DOPPLER_FLUTTER) -- $(FLUTTER) run $(FIREBASE_RUN_ARG) $(RUN_ARGS); \
	fi

build: ensure-fvm doppler-check
	@if [ -n "$(ANDROID_JAVA_HOME)" ]; then \
		export JAVA_HOME="$(ANDROID_JAVA_HOME)"; \
		export PATH="$$JAVA_HOME/bin:$$PATH"; \
		$(FLUTTER) config --jdk-dir "$$JAVA_HOME" >/dev/null; \
	fi; \
	export GRADLE_OPTS="$$GRADLE_OPTS $(GRADLE_COMMON_OPTS)"; \
	export GRADLE_USER_HOME="$(GRADLE_USER_HOME_DIR_POSIX)"; \
	mkdir -p "$(GRADLE_USER_HOME_DIR_POSIX)"; \
	$(HEAVY) $(DOPPLER_FLUTTER) --release-platform android -- $(FLUTTER) build apk --obfuscate --split-debug-info=build/app/outputs/symbols $(BUILD_ARGS)

build-aab: ensure-fvm doppler-check
	@if [ -n "$(ANDROID_JAVA_HOME)" ]; then \
		export JAVA_HOME="$(ANDROID_JAVA_HOME)"; \
		export PATH="$$JAVA_HOME/bin:$$PATH"; \
		$(FLUTTER) config --jdk-dir "$$JAVA_HOME" >/dev/null; \
	fi; \
	export GRADLE_OPTS="$$GRADLE_OPTS $(GRADLE_COMMON_OPTS)"; \
	export GRADLE_USER_HOME="$(GRADLE_USER_HOME_DIR_POSIX)"; \
	mkdir -p "$(GRADLE_USER_HOME_DIR_POSIX)"; \
	$(HEAVY) $(DOPPLER_FLUTTER) --release-platform android -- $(FLUTTER) build appbundle --release --obfuscate --split-debug-info=build/app/outputs/symbols $(BUILD_ARGS)
	@if [ "$(SENTRY_UPLOAD)" = "true" ]; then \
		DOPPLER_PROJECT=$(DOPPLER_PROJECT) SENTRY_DOPPLER_CONFIG=$(SENTRY_DOPPLER_CONFIG) DART_CMD="$(DART)" ./tool/sentry_upload.sh; \
	fi

# Attach the Play-signed universal APK to a GitHub release. See docs/features/public-apk.md.
# make public-apk TAG='v3.18.2+359' DRY_RUN=1
public-apk:
	@test -n "$(TAG)" || { echo "Set TAG, for example TAG='v3.18.2+359'."; exit 1; }
	@python3 tool/public_apk.py --tag '$(TAG)' $(if $(DRY_RUN),--dry-run,) $(PUBLIC_APK_ARGS)

# Shorebird store releases and over-the-air Dart patches. See docs/development/ota.md.
ensure-shorebird:
	@$(SHOREBIRD) --version >/dev/null 2>&1 || { \
		echo "Shorebird CLI $$(python3 tool/shorebird_ota.py cli-version) is not installed. See docs/development/ota.md."; \
		exit 1; \
	}

release-android: ensure-fvm ensure-shorebird doppler-check
	@if [ -n "$(ANDROID_JAVA_HOME)" ]; then \
		export JAVA_HOME="$(ANDROID_JAVA_HOME)"; \
		export PATH="$$JAVA_HOME/bin:$$PATH"; \
		$(FLUTTER) config --jdk-dir "$$JAVA_HOME" >/dev/null; \
	fi; \
	export GRADLE_OPTS="$$GRADLE_OPTS $(GRADLE_COMMON_OPTS)"; \
	export GRADLE_USER_HOME="$(GRADLE_USER_HOME_DIR_POSIX)"; \
	mkdir -p "$(GRADLE_USER_HOME_DIR_POSIX)"; \
	$(HEAVY) $(DOPPLER_FLUTTER) --release-platform android -- $(SHOREBIRD) release android --flutter-version=$(FLUTTER_PIN) --obfuscate --split-debug-info=build/app/outputs/symbols $(BUILD_ARGS)
	@case " $(BUILD_ARGS) " in \
		*" --dry-run "*|*" -n "*) echo "Dry run: skipping Sentry upload and Shorebird tag push." ;; \
		*) if [ "$(SENTRY_UPLOAD)" = "true" ]; then \
			DOPPLER_PROJECT=$(DOPPLER_PROJECT) SENTRY_DOPPLER_CONFIG=$(SENTRY_DOPPLER_CONFIG) DART_CMD="$(DART)" ./tool/sentry_upload.sh || exit $$?; \
		fi; \
		git push origin "refs/tags/$$(cat build/shorebird/release-tag-android)" ;; \
	esac

release-ios: ensure-fvm ensure-shorebird doppler-check
	@if [ -z "$(BUILD_NUMBER)" ]; then \
		echo "Usage: make release-ios BUILD_NUMBER=353"; \
		exit 1; \
	fi
	@$(HEAVY) $(DOPPLER_FLUTTER) --release-platform ios -- $(SHOREBIRD) release ios --flutter-version=$(FLUTTER_PIN) --build-number=$(BUILD_NUMBER) --obfuscate --split-debug-info=build/ios/outputs/symbols $(IOS_BUILD_ARGS)
	@case " $(IOS_BUILD_ARGS) " in \
		*" --dry-run "*|*" -n "*) echo "Dry run: skipping Sentry upload and Shorebird tag push." ;; \
		*) if [ "$(SENTRY_UPLOAD)" = "true" ]; then \
			DOPPLER_PROJECT=$(DOPPLER_PROJECT) SENTRY_DOPPLER_CONFIG=$(SENTRY_DOPPLER_CONFIG) DART_CMD="$(DART)" ./tool/sentry_upload.sh || exit $$?; \
		fi; \
		git push origin "refs/tags/$$(cat build/shorebird/release-tag-ios)" ;; \
	esac

patch: ensure-fvm ensure-shorebird doppler-check
	@if [ "$(PLATFORM)" != "android" ] && [ "$(PLATFORM)" != "ios" ] || [ -z "$(RELEASE_VERSION)" ]; then \
		echo "Usage: make patch PLATFORM=android|ios RELEASE_VERSION=3.14.0+353 [TRACK=staging]"; \
		exit 1; \
	fi
	@if [ -n "$(ALLOW_STORAGE_CHANGES)" ] && [ "$(ALLOW_STORAGE_CHANGES)" != "1" ]; then \
		echo "ALLOW_STORAGE_CHANGES must be empty or 1."; \
		exit 1; \
	fi
	@git fetch --quiet origin 'refs/tags/shorebird/*:refs/tags/shorebird/*'
	@if [ -n "$(ANDROID_JAVA_HOME)" ]; then \
		export JAVA_HOME="$(ANDROID_JAVA_HOME)"; \
		export PATH="$$JAVA_HOME/bin:$$PATH"; \
		$(FLUTTER) config --jdk-dir "$$JAVA_HOME" >/dev/null; \
	fi; \
	export GRADLE_OPTS="$$GRADLE_OPTS $(GRADLE_COMMON_OPTS)"; \
	export GRADLE_USER_HOME="$(GRADLE_USER_HOME_DIR_POSIX)"; \
	mkdir -p "$(GRADLE_USER_HOME_DIR_POSIX)"; \
	python3 tool/shorebird_ota.py make-patch "$(PLATFORM)" "$(RELEASE_VERSION)" "$(TRACK)" "$(SHOREBIRD)" "$(DOPPLER_FLUTTER)" \
		"$(if $(filter 1,$(ALLOW_STORAGE_CHANGES)),1,0)" "$(PATCH_ARGS)" "$(SENTRY_UPLOAD)" "$(SENTRY_DOPPLER_CONFIG)" "$(DART)"

patch-list: ensure-shorebird doppler-check
	@if [ -z "$(RELEASE_VERSION)" ]; then echo "Usage: make patch-list RELEASE_VERSION=3.14.0+353"; exit 1; fi
	@$(DOPPLER_FLUTTER) -- $(SHOREBIRD) patches list --release-version=$(RELEASE_VERSION)

patch-promote: ensure-shorebird doppler-check
	@if [ -z "$(RELEASE_VERSION)" ] || [ -z "$(PATCH_NUMBER)" ]; then \
		echo "Usage: make patch-promote RELEASE_VERSION=3.14.0+353 PATCH_NUMBER=1"; \
		exit 1; \
	fi
	@$(DOPPLER_FLUTTER) -- $(SHOREBIRD) patches promote --release-version=$(RELEASE_VERSION) --patch-number=$(PATCH_NUMBER)

patch-rollback: ensure-shorebird doppler-check
	@if [ -z "$(RELEASE_VERSION)" ] || [ -z "$(PATCH_NUMBER)" ]; then \
		echo "Usage: make patch-rollback RELEASE_VERSION=3.14.0+353 PATCH_NUMBER=1"; \
		exit 1; \
	fi
	@$(DOPPLER_FLUTTER) -- $(SHOREBIRD) patches rollback --release-version=$(RELEASE_VERSION) --patch-number=$(PATCH_NUMBER)

# Cloud Functions config comes from Doppler ($(FUNCTIONS_DOPPLER_CONFIG)). Values are piped, never printed.
functions-env:
	@case "$$COIN_PACKS_ALLOW_SANDBOX" in true|false) ;; *) echo "COIN_PACKS_ALLOW_SANDBOX must be true or false"; exit 1;; esac
	@set -e; out=functions/.env; tmp="$$(mktemp "$$out.XXXXXX")"; trap 'rm -f "$$tmp"' EXIT; \
	for k in $(FUNCTIONS_ENV_KEYS); do \
		v="$$(doppler secrets get $$k --plain --project $(DOPPLER_PROJECT) --config $(FUNCTIONS_DOPPLER_CONFIG) 2>/dev/null)" || { echo "Could not read $$k from Doppler"; exit 1; }; \
		[ -n "$$v" ] || { echo "Doppler $(FUNCTIONS_DOPPLER_CONFIG) has no value for $$k"; exit 1; }; \
		printf '%s=%s\n' "$$k" "$$v" >> "$$tmp"; \
	done; \
	printf 'COIN_PACKS_ALLOW_SANDBOX=%s\n' "$$COIN_PACKS_ALLOW_SANDBOX" >> "$$tmp"; \
	mv "$$tmp" "$$out"; \
	echo "Wrote $$out ($(FUNCTIONS_ENV_KEYS) COIN_PACKS_ALLOW_SANDBOX=$$COIN_PACKS_ALLOW_SANDBOX)"

functions-secrets-sync:
	@set -e; for k in $(FUNCTIONS_SECRETS); do \
		v="$$(doppler secrets get $$k --plain --project $(DOPPLER_PROJECT) --config $(FUNCTIONS_DOPPLER_CONFIG) 2>/dev/null)" || { echo "Could not read $$k from Doppler"; exit 1; }; \
		[ -n "$$v" ] || { echo "Doppler $(FUNCTIONS_DOPPLER_CONFIG) has no value for $$k"; exit 1; }; \
		printf '%s' "$$v" | firebase functions:secrets:set $$k --data-file=- $(FIREBASE_ARGS) >/dev/null 2>&1 || { echo "Could not sync $$k to Firebase"; exit 1; }; \
		echo "Synced $$k from Doppler $(FUNCTIONS_DOPPLER_CONFIG)"; \
	done

functions-deploy: functions-env
	@cd functions && npm run build
	@firebase deploy --only functions,firestore:indexes $(FIREBASE_ARGS)

deploy-drift: ## Read only: compare master with production and print the deploy plan (JSON=1 for JSON)
	@cd functions && npm run build $(if $(JSON),>&2,)
	@python3 tool/deploy_drift.py $(if $(JSON),--json,)

gradle-reset:
	@echo "Stopping Gradle daemons and clearing transform cache..."
	@if [ -n "$(ANDROID_JAVA_HOME)" ]; then \
		JAVA_HOME="$(ANDROID_JAVA_HOME)" GRADLE_USER_HOME="$(GRADLE_USER_HOME_DIR_POSIX)" ./android/gradlew --stop >/dev/null 2>&1 || true; \
	else \
		GRADLE_USER_HOME="$(GRADLE_USER_HOME_DIR_POSIX)" ./android/gradlew --stop >/dev/null 2>&1 || true; \
	fi
	@if [ -z "$(GRADLE_VERSION)" ]; then \
		echo "Could not parse Gradle version from android/gradle/wrapper/gradle-wrapper.properties" >&2; \
		exit 1; \
	fi
	@rm -rf "$(GRADLE_USER_HOME_DIR_POSIX)/caches/$(GRADLE_VERSION)/transforms" "$(GRADLE_USER_HOME_DIR_POSIX)/daemon" "$(GRADLE_USER_HOME_DIR_POSIX)/workers" || true
	@echo "Gradle cache reset complete."

size-android: ensure-fvm
	@mkdir -p build/size/local
	@./tool/write_firebase_options_stub.sh
	@$(FLUTTER) build apk --release --target-platform=$(APP_SIZE_TARGET_PLATFORM) --obfuscate --split-debug-info=build/size/local/symbols --dart-define=SKIP_FIREBASE_INIT=true > build/size/local/build.log 2>&1
	@cp build/app/outputs/flutter-apk/app-release.apk build/size/local/app-release.apk
	@echo "APK + build log written to build/size/local"

sentry-size-upload:
	@DOPPLER_PROJECT=$(DOPPLER_PROJECT) SENTRY_DOPPLER_CONFIG=$(SENTRY_DOPPLER_CONFIG) AAB_PATH=$(SENTRY_SIZE_AAB) ./tool/sentry_size_upload.sh

attach: ensure-fvm
	@if [ -n "$(DEVICE)" ]; then \
		$(FLUTTER) attach -d "$(DEVICE)"; \
	else \
		$(FLUTTER) attach; \
	fi

ios-setup: ensure-fvm
	@if [ "$$(uname -s)" != "Darwin" ]; then \
		echo "Skipping iOS setup (requires macOS)."; \
		exit 0; \
	fi
	@command -v pod >/dev/null 2>&1 || { \
		echo "CocoaPods is not installed. Install it first (example): sudo gem install cocoapods"; \
		exit 1; \
	}
	@$(FLUTTER) precache --ios
	@if [ ! -f ios/Runner/GoogleService-Info.plist ]; then 		cp ios/Runner/GoogleService-Info.plist.stub ios/Runner/GoogleService-Info.plist; 		echo "Installed stub ios/Runner/GoogleService-Info.plist for local builds."; 	fi
	@cd ios && export LANG=en_US.UTF-8 && export LC_ALL=en_US.UTF-8 && pod deintegrate && pod install --repo-update
	@echo "iOS pods setup complete."

build-ios: ensure-fvm doppler-check
	@$(HEAVY) $(DOPPLER_FLUTTER) --release-platform ios -- $(FLUTTER) build ios $(IOS_BUILD_ARGS)

build-ipa: ensure-fvm doppler-check
	@if [ -z "$(BUILD_NUMBER)" ]; then \
		echo "Usage: make build-ipa BUILD_NUMBER=303"; \
		exit 1; \
	fi
	@$(HEAVY) $(DOPPLER_FLUTTER) --release-platform ios -- $(FLUTTER) build ipa --release --build-number=$(BUILD_NUMBER) --obfuscate --split-debug-info=build/ios/outputs/symbols $(IOS_BUILD_ARGS)
	@if [ "$(SENTRY_UPLOAD)" = "true" ]; then \
		DOPPLER_PROJECT=$(DOPPLER_PROJECT) SENTRY_DOPPLER_CONFIG=$(SENTRY_DOPPLER_CONFIG) DART_CMD="$(DART)" ./tool/sentry_upload.sh; \
	fi

ifeq ($(CI),true)
ensure-fvm:
	@true
else
ensure-fvm:
	@fvm --version >/dev/null 2>&1 || ( \
		echo fvm is not installed. && \
		echo Install it first example: dart pub global activate fvm && \
		exit 1 \
	)
endif

update-flutter: ensure-fvm
	@if [ -z "$(VERSION)" ]; then \
		echo "Usage: make update-flutter VERSION=3.42.0"; \
		exit 1; \
	fi
	@fvm use "$(VERSION)" --force
	@fvm install "$(VERSION)"
	@$(FLUTTER) --version
	@$(FLUTTER) pub get
	@echo "Pinned Flutter version updated to $(VERSION). Commit .fvmrc."

repo-assets-check:
	@python3 tool/check_repo_assets.py

store-listings-check:
	@python3 tool/check_store_listings.py
	@python3 -m unittest tool.check_store_listings_test

# Store screenshots + Play feature graphic. Needs web/node_modules (cd web && npm ci). See tool/store_art/README.md.
.PHONY: store-art
store-art:
	@node tool/store_art/render.mjs --set $(or $(SET),all) --locale $(or $(LOCALE),all) --out build/store-art

.PHONY: duo-check
duo-check:
	@node tool/generate_duo_reveal.mjs --check
	@node tool/generate_duo_web_copy.mjs --check
	@node --test tool/generate_duo_reveal.test.mjs tool/generate_duo_web_copy.test.mjs

# These rewrite generated files, so they must finish before a check reads the tree.
STATIC_WRITERS := get l10n-gen-check analytics-schema-check
# These only read the tree, so they can run together. A check that writes to the tree belongs above.
STATIC_READERS := guard-test analyze dart-tool-tests format-check l10n-audit-check env-guard secrets-guard version-guard duo-check no-dynamic-guard firestore-guard no-shape-parse-guard design-tokens-check design-lint design-lint-test docs-paths-check find-unused-ci cloudflare-worker-check

.PHONY: ci-static ci-static-parallel ci-static-readers test-shard
ci-static: $(STATIC_WRITERS) $(STATIC_READERS)

ci-static-readers: $(STATIC_READERS) $(STATIC_EXTRA)

# Hosted CI. Needs GNU make 4 for --output-sync, so macOS keeps ci-static.
ci-static-parallel: $(STATIC_WRITERS)
	@$(MAKE) --no-print-directory -j4 --keep-going --output-sync=target ci-static-readers

# Local CI remains complete. Hosted CI runs these three parts in separate jobs.
# Keep secrets-guard explicit for doppler_guard.sh. Make runs it only once.
ci: ci-static secrets-guard repo-assets-check store-listings-check test

.PHONY: native-android-check native-ios-check ios-strip-test
native-android-check: get
	@tool/write_firebase_options_stub.sh
	@JAVA_HOME="$(ANDROID_JAVA_HOME)" $(HEAVY) $(FLUTTER) build apk --debug --dart-define=SKIP_FIREBASE_INIT=true
	@cd android && JAVA_HOME="$(ANDROID_JAVA_HOME)" $(subst tool/,../tool/,$(HEAVY)) ./gradlew :app:testDebugUnitTest :cloud_functions:testDebugUnitTest :app:lintDebug $(GRADLE_COMMON_OPTS)

ios-strip-test:
	@python3 ios/scripts/test_strip_embedded_frameworks.py

native-ios-check: get ios-strip-test
	@tool/write_firebase_options_stub.sh
	@test -f ios/Runner/GoogleService-Info.plist || cp ios/Runner/GoogleService-Info.plist.stub ios/Runner/GoogleService-Info.plist
	@swift test --package-path ios
	@check_dir=$$(mktemp -d); \
	xcrun swiftc -swift-version 6 -parse-as-library \
		packages/cloud_functions/ios/cloud_functions/Sources/cloud_functions/CodecUtility.swift \
		packages/cloud_functions/ios/cloud_functions/Sources/cloud_functions/FunctionsArguments.swift \
		packages/cloud_functions/native_tests/NativeSwiftCheck.swift \
		-o "$$check_dir/cloud-functions-check" && "$$check_dir/cloud-functions-check"
	@$(FLUTTER) build ios --config-only --debug --no-codesign --dart-define=SKIP_FIREBASE_INIT=true
	@$(HEAVY) xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -configuration Debug \
		-sdk iphonesimulator -destination 'generic/platform=iOS Simulator' ARCHS=arm64 ONLY_ACTIVE_ARCH=YES COMPILATION_CACHE_ENABLE_CACHING=YES \
		-derivedDataPath build/ios/native-tests build-for-testing CODE_SIGNING_ALLOWED=NO FLUTTER_BUILD_MODE=debug

RELEASE_TEST_COMMAND = $(FLUTTER) test --no-pub $(TEST_FLAGS) --dart-define=dart.vm.product=true --dart-define=PRISM_PERF_AUTODRIVE=true test/core/debug/performance_probe_release_test.dart test/core/platform/cloud_functions_perf_test.dart

test: get
	@if ls test/*_test.dart >/dev/null 2>&1 || find test -name '*_test.dart' -print -quit | grep -q .; then \
		$(if $(HEAVY),$(HEAVY) "$(SHELL)" -c '$(subst ','\'',$(DARTGO) test --no-pub $(TEST_FLAGS) && $(RELEASE_TEST_COMMAND))',$(DARTGO) test --no-pub $(TEST_FLAGS) && $(RELEASE_TEST_COMMAND)); \
	else \
		echo "No test files found, skipping."; \
	fi

test-shard: get
	@python3 tool/run_flutter_test_shard.py --total-shards=$(TEST_TOTAL_SHARDS) --shard-index=$(TEST_SHARD_INDEX) -- $(DARTGO) test --no-pub $(TEST_FLAGS)
	@if [ "$(TEST_SHARD_INDEX)" = 0 ]; then $(RELEASE_TEST_COMMAND); fi

.PHONY: test-qa-render
test-qa-render: ensure-fvm
	@$(FLUTTER) test $(QA_RENDER_TARGET) --dart-define=QA_RENDER=true $(QA_RENDER_FLAGS)

cloudflare-worker-check:
	@sh ./tool/cloudflare-worker-check.sh

find-unused: ensure-fvm ## Find unreachable files and unused public symbols
	@$(DART) tool/find_unused_code.dart

find-unused-html: ensure-fvm ## Find unused code + open HTML visual report
	@$(DART) tool/find_unused_code.dart --html

.PHONY: find-unused-test dart-tool-tests
find-unused-test: ensure-fvm
	@$(FLUTTER) test --no-pub tool/find_unused_code_test.dart

dart-tool-tests: ensure-fvm
	@$(FLUTTER) test --no-pub tool/l10n_audit_test.dart tool/find_unused_code_test.dart

find-unused-ci: ensure-fvm ## Fail if find-unused diverges from allowlist
	@report=$$(mktemp) && trap 'rm -f "$$report"' EXIT && \
		$(DART) tool/find_unused_code.dart --json > "$$report" && \
		$(DART) tool/validate_find_unused_allowlist.dart "$$report" tool/find_unused_allowlist.json

.PHONY: test-coverage test-functions-coverage test-coverage-tool
test-coverage: ensure-fvm
	@FLUTTER="$(FLUTTER)" DART="$(DART)" bash tool/flutter_coverage.sh

test-functions-coverage:
	@bash tool/functions_coverage.sh

test-coverage-tool: ensure-fvm
	@FLUTTER="$(FLUTTER)" DART="$(DART)" python3 -m unittest discover -s tool -p 'test_coverage*test.py'
