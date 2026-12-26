# Thrift Sack Tycoon (ชื่อชั่วคราว)

เกม Roblox แนว Tycoon + Gacha + Trading — โค้ดเขียนด้วย Luau และ sync เข้า Studio ด้วย [Rojo](https://rojo.space) 7.7.1

## โครงสร้าง (ไฟล์ → ตำแหน่งใน Studio)

| ไฟล์ | ใน Studio |
|---|---|
| `src/shared/Config/*.luau` | `ReplicatedStorage.Shared.Config` (ModuleScript) |
| `src/server/init.server.luau` | `ServerScriptService.Server` (Script ตัวบูต) |
| `src/server/Services/*.luau` | `ServerScriptService.Server.Services` (ModuleScript) |
| `src/client/init.client.luau` | `StarterPlayer.StarterPlayerScripts.Client` |
| (ใน `default.project.json`) | `ReplicatedStorage.Remotes` (Folder) |

## เริ่มทำงาน

```bash
rojo build -o "Project-Game-Roblox.rbxlx"   # ทำครั้งแรกครั้งเดียว
rojo serve                                   # เปิดค้างไว้ระหว่างเขียนโค้ด
```

เปิด `Project-Game-Roblox.rbxlx` ใน Studio → แท็บ Plugins → Rojo → Connect

## ตั้งค่าที่ต้องทำเองใน Studio / Creator Hub

1. **Publish เกม**: File → Publish to Roblox (DataStore ใช้ได้เฉพาะเกมที่ publish แล้ว)
2. **เปิด DataStore ใน Studio**: Home → Game Settings → Security → เปิด *Enable Studio Access to API Services*
   (ถ้าไม่เปิด เกมยังรันได้ แต่จะใช้ที่เก็บชั่วคราวและขึ้น warning ใน Output)
3. **ผู้เล่นสูงสุด 6 คน**: Creator Hub → เกมของคุณ → Places → Configure Place → Server Size = 6
4. **ล็อตร้าน**: ถ้ายังไม่มี `Workspace.Plots` ระบบจะสร้างล็อตชั่วคราว 6 ล็อตรอบจุด (0,0,0) ให้เอง
   ถ้าจะสร้างล็อตเอง ให้ทำตามโครงสร้างที่อธิบายไว้หัวไฟล์ `src/server/Services/PlotService.luau`
   แล้ว **Save ไฟล์ place** (Rojo ไม่ลบของที่สร้างใน Workspace)

## สถานะ

- [x] Phase 1 ข้อ 1 — ล็อตร้าน 6 ล็อต (`PlotService`)
- [x] Phase 1 ข้อ 2 — เงิน + DataStore + session lock (`DataService`)
- [x] Phase 1 ข้อ 3 — Config: `Rarities`, `ShirtTemplates`, `SackTypes`, `GameConfig`
- [x] Phase 1 ข้อ 4 — โกดัง: กระสอบ 5 แบบมีของตลอด + ซื้อ + แบก/ขึ้นซาเล้ง (`SackService`, `FactoryBuilder`)
- [x] Phase 1 ข้อ 5 — เปิดกระสอบ → สุ่มเสื้อ + คลังเสื้อ + หน้าอัตราสุ่ม (`SackOpenService`, `InventoryService`, `ShirtGenerator`)
- [x] Phase 1 ข้อ 6 — วางขาย + ตั้งราคา + NPC หยิบเสื้อไปจ่ายที่เคาน์เตอร์ + กดคิดเงิน (`ShopService`, `NPCService`, `DisplayController`)
- [x] ตกแต่งร้าน: ราวตากผ้า / ตู้โชว์ / กรอบรูป วางได้อิสระ ย้าย/ขายคืนได้ (`DecorService`, `DecorController`, `PlacementRules`)
- [x] ก่อสร้างร้าน: ซื้อที่ดินทีละช่อง 10x10 · ลากผนัง/ประตู/ประตูใหญ่/หน้าต่าง · มุงหลังคา · ทาสี/เปลี่ยนวัสดุ ผนัง-พื้น-หลังคา · กันวางของปิดทางลูกค้าไปเคาน์เตอร์ (`BuildService`, `BuildController`, `Shared/Building/*`, `Config/BuildConfig`)
- [x] ของวางในร้าน 146 ชิ้น + โครงสร้าง 32 แบบ + วัสดุ 44 + สี 23 · หลักตั้งราคาอยู่หัวไฟล์ `Config/FurnitureCatalog` และ `Config/BuildConfig` · โมเดลอยู่ใน `Building/CatalogBuilder`
- [x] ความสวยของร้าน: ของแต่งร้านเพิ่มคะแนนความน่าเข้า (`Furniture.ShopBeauty` → `Shared/Building/ShopScore`) · เคาน์เตอร์รุ่นดีรับลูกค้าพร้อมกันได้มากขึ้น
- [x] ของแต่งร้านจากแมพ ( `ReplicatedStorage.FurnitureModels` สร้างด้วย `ServerStorage.MapTools.DecorImport` ใน place ไม่ได้อยู่ใน git)
- [x] แผนคอเกม เฟส 1: ซาเล้งขน 3 ใบ (`VehicleService`, `SalengBuilder`, client `VehicleController`) · ชั้นกระสอบ/ตู้เก็บเสื้อ · กันดวงซวย · กันหมดตัว · ร้านเริ่มต้นแบบเพิงเก่ามีลานจอดรถ
- [x] UI ใหม่ทั้งชุด (`UI/Theme`, `HudController`)
- [x] แผนคอเกม เฟส 2: คนเดินผ่านหน้าร้านเลี้ยวเข้าตามความน่าเข้า ดาวร้าน 1 ถึง 5 (`ShopScoreService`, `ShopZones`, client `ShopReportController`) · ลูกค้ามีหมวดที่อยากได้ ต่อราคาที่เคาน์เตอร์ (`NPCService`, client `HaggleController`) · เทรนด์ทุก 10 นาที (`TrendService`) · ปุ่มราคา ถูก/กลาง/แพง และคำบ่นบีบช่วงราคา · ตัวเลขทั้งหมดอยู่ใน `Config/CustomerConfig`
- [x] แผนคอเกม เฟส 3: พนักงาน 4 ตำแหน่ง 5 ระดับ โฆษณา ช่วงคนแห่ สรุปตอนไม่อยู่ร้าน (`StaffService`, `ManageService`, `RushService`, `LedgerService`, client `ManageController`) · ตัวเลขอยู่ใน `Config/StaffConfig`
- [x] แผนคอเกม เฟส 4: งานส่งของ ไรเดอร์ รถกระบะ ลูกค้าขับรถมาจอด ป้ายเปิดปิดร้าน ถูกใจร้าน (`DeliveryService`, `ParkingService`, `VehicleService`, client `DeliveryController`) · `Config/DeliveryConfig`, `Config/VehicleConfig`
- [x] แผนคอเกม เฟส 5: เสื้อป้ายทอง 1 ใน 500 · เสื้อ 40 แบบ (21 แบบเป็นการย้อมสีจากรูปเดิม ใส่รูปจริงทีหลังได้ที่ `ShirtTemplates` ช่อง TextureId) · อัลบั้ม 3 ช่องต่อแบบ ครบหมวดได้ของแต่งพิเศษ (`AlbumService`) · ของอวดรวย ซาเล้งทอง · ภารกิจรายวัน (`DailyService`, `Config/DailyConfig`) · อันดับร้าน ไปดูร้านคนอื่น (`RankService`, client `QuestController`)
- [x] แผนคอเกม เฟส 6: ทูทอเรียลข้ามได้ แถบเป้าหมายต่อไป คำแนะนำตามจังหวะ (`TutorialService`, `Config/GuideConfig`, client `GuideController`) · สถิติเข้า Analytics ของ Roblox (`StatsService` ส่งเฉพาะเกมจริง ไม่ส่งใน Studio)
- [x] เสียงในร้าน (client `SoundController`) ปิดได้ในหน้าตั้งค่าเสียง

## ก่อนเปิดเกมจริง (ต้องทำในเว็บ Roblox)

- [x] ตั้ง Server Size = 6
- [x] เปิด Streaming ในแมพ (โหลดรอบตัว 128 ถึง 1024 studs) เมนู ภาพรวมแปลง รถไฟ วาร์ป แก้ให้รองรับแล้ว
- [ ] เช็กรายชื่อแอดมินใน `GameConfig.Admin` คนในรายชื่อเห็นปุ่มหลังบ้าน (F4) ในเกมจริงและแจกเงิน/กระสอบได้
- [ ] ตัวเลขหลังบ้านเก็บใน DataStore `AdminMetrics_v1` เริ่มนับตอนเปิดเกมจริง (ใน Studio นับแค่เซิร์ฟที่เปิดอยู่)
- [ ] ลองเข้า ออก เข้าใหม่ในเกมที่ publish แล้ว เช็กว่าข้อมูลอยู่ครบ (ใน Studio ใช้ที่เก็บชั่วคราว)
- [ ] อยากให้ Roblox โชว์อันดับเพื่อน/โลกในรายชื่อผู้เล่น: ลงทะเบียน OrderedDataStore ชื่อ `TotalEarned_v1` ใน Creator Hub > Leaderboards
- [ ] `GameConfig.Dev.OnlyInStudio` เป็น true แล้ว บัญชีทดสอบไม่มีสิทธิ์พิเศษในเกมจริง

## TODO สำคัญ

- [ ] **เปลี่ยน DataService ไปใช้ ProfileStore ก่อนเริ่มทำระบบเทรด (Phase 3 ข้อ 12)**
  — ตอนนี้ใช้ session lock ที่เขียนเอง ซึ่งพอสำหรับช่วงพัฒนา แต่ระบบเทรดเสี่ยงของเบิ้ล ต้องใช้ตัวที่ผ่านการทดสอบมาแล้ว
  แก้แค่ข้างใน `DataService.luau` โดยให้ API (`GetData`, `AddMoney`, `TrySpend`, `ProfileLoaded`) เหมือนเดิม
