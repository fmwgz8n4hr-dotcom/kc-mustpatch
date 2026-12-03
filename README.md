# KC MustPatch

曹操司机 (`com.caocao.dcdriver`) 接单设置的「必接订单」开关压制。

触发构建：2026-12-03 public repo -> macOS runner

## 它做什么

扫描类名含 `Order/Setting/Receive/Level/Dispatch/Car/Driver` 的类，把名字带 `Must/Require/Force/Compulsory` 且返回 BOOL 的 getter 替换成 `return NO`。不碰 setter。

## 先 dryRun

```bash
cat > /var/mobile/Library/Preferences/com.kc.mustpatch.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>dryRun</key><true/>
    <key>fullScan</key><false/>
</dict>
</plist>
EOF
killall -9 DCDriver
log stream --style compact --predicate 'eventMessage CONTAINS "[KCMustPatch]"'
```

命中清单出来后，把 `dryRun` 改成 false 再生效。

## 构建

Actions 自动编 roothide 包，产物落在 `dist/`。

本地：

```bash
cp control.roothide control
make package THEOS_PACKAGE_SCHEME=roothide FINALPACKAGE=1
```

## 边界

只改客户端判断。服务端若强制派单，标签消失但拒单仍会被记录。验证：挑一个「必接」单点拒单，看是否掉分。
