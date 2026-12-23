#!/bin/sh
# 화면 크기와 창들을 앞에서 뒤 순서로 출력
osascript -l JavaScript <<'JS'
ObjC.import('CoreGraphics'); ObjC.import('AppKit');
const list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1|16, 0)));
const f = $.NSScreen.mainScreen.frame;
const out = list.filter(w => w.kCGWindowLayer === 0 && w.kCGWindowBounds.Width > 80 && w.kCGWindowBounds.Height > 40).map((w,i) => { const b = w.kCGWindowBounds; return (i+1)+'. '+w.kCGWindowOwnerName+' x='+b.X+' y='+b.Y+' w='+b.Width+' h='+b.Height; });
['screen '+f.size.width+'x'+f.size.height].concat(out).join('\n');
JS
