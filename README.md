# Air6 Controller

专为运行 OpenWrt（`luci-app-cmodem` + `ubus`）的 **SoftBank Air6 CPE（MediaTek T830 MT6990 / Quectel RG620T / MT7990 Wi-Fi 7）** 打造的原生 SwiftUI iOS 控制端，兼容 iOS 17.0 – iOS 27+。

## 核心功能

- **概览看板**：运营商、NR-SA/LTE 制式、主频段/带宽/PCI、RSRP/SINR/RSRQ/CQI、上下行签约速率与 QCI 等级（`get_sim_qci`）、实时速率单调平滑曲线、RSRP 历史趋势、多区域芯片/功放温控与系统负载。
- **网络与基带**：5G/4G 载波聚合（CA）全景与开关、服务与邻区扫描（一键锁小区）、5G NR / 4G LTE / 3G UMTS 频段锁定、单/多小区锁定与解除、网络制式/射频（CFUN）/APN 配置。
- **短信中心**：按号码聚合会话、SIM 存储容量、验证码自动提取一键复制、新建/回复/删除短信、短信转发（Server酱 / 手机转号 / SMTP）配置。
- **工具箱**：Wi-Fi 7 三频（2.4G / 5G / 6G）状态与 DHCP 终端（自动匹配无线频段与信号强度）、每日流量统计图表、本地流式网络测速（不写入路由器）、AT 指令终端、OpenClash / PassWall 服务控制、模组与系统详细信息、LuCI 与 TTYD 快捷入口。
- **安全保护**：所有涉及修改、发送、锁频/锁小区、服务启停、重启的操作均具备二次确认弹窗。
- **小组件与灵动岛**：内置 `Air6StatusWidget`（小号/中号桌面小组件 + 锁屏与灵动岛实时活动）。

## 编译与打包未签名 IPA

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project Air6Controller.xcodeproj \
  -target Air6Controller \
  -configuration Release \
  -sdk iphoneos \
  SYMROOT=build \
  OBJROOT=build/Intermediates \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build

mkdir -p build/ipa_stage/Payload dist
cp -R "build/Release-iphoneos/Air6 Controller.app" build/ipa_stage/Payload/
(cd build/ipa_stage && zip -qry ../../dist/Air6Controller.ipa Payload)
```

生成的未签名 IPA 可使用个人或企业证书直接自签安装。
