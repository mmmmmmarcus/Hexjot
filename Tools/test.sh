#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 6 Shared/Note{Engine,Editing,Images,Store,SyncDocument,CloudRecord,PaperRules}.swift Shared/{AppLog,EmojiPicker,JotterRenameMigration}.swift Mac/{NoteSwipeNavigation,HotKeys,UpdateChecker}.swift Tools/note-test.swift -o build/note-test
build/note-test
swiftc -swift-version 6 Shared/*.swift Shared/Calculator/*.swift iOS/Note{InputRules,SwitchMotion}.swift iOS/CameraPreviewMode.swift Tools/note-ios-test.swift -o build/ios-test
build/ios-test
swiftc -swift-version 6 Mac/{Theme,NoteMarkdownEditor,NoteSwipeNavigation}.swift Shared/Note{Engine,Editing,PaperRules}.swift Shared/Calculator/*.swift Shared/{CalcCurrency,CurrencyData.generated}.swift Tools/note-editor-test.swift -o build/editor-test
build/editor-test
