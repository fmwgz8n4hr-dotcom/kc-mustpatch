# KC MustPatch

曹操司机 (`com.caocao.dcdriver`) 接单设置的「必接订单」开关压制。

build trigger: 2 (public repo, macOS)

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
```

## 边界

只改客户端判断。服务端强制派单时，标签消失但拒单仍会被记录。
