\# MyOfficeAccountApi｜帳號資料管理 API



\## 1. 專案簡介



本專案使用 ASP.NET Core Web API (.NET 10) 與 SQL Server 實作帳號資料管理功能，包含新增、單筆查詢、清單查詢、編輯及刪除。



主要實作重點：



\- RESTful API 與 HTTP Status Code

\- Idempotency-Key 冪等性控制

\- SQL Server Transaction

\- 帳號異動紀錄

\- Soft Delete 邏輯刪除

\- 輸入資料驗證

\- 統一 JSON 錯誤處理

\- HTTP 與 SQL Server 自動化驗證



\## 2. 使用技術



| 技術 | 用途 |

|---|---|

| ASP.NET Core Web API (.NET 10) | API 開發 |

| C# | 後端程式設計 |

| SQL Server | 資料儲存 |

| Dapper | 資料庫存取與參數化查詢 |

| Microsoft.Data.SqlClient | SQL Server 連線與交易 |

| Dependency Injection | 相依性注入 |

| Repository Pattern | 封裝資料存取邏輯 |

| Middleware | 全域例外處理 |

| Swagger | API 文件與操作測試 |

| PowerShell | 自動化整合驗證 |

| Git | 版本控制 |



\## 3. 專案結構



```text

MyOfficeAccountApi/

├── Database/

│   └── 01\_Init.sql

├── Tests/

│   └── Verify-Api.ps1

├── MyOfficeAccount.Api/

│   ├── Controllers/

│   ├── DTOs/

│   ├── Middleware/

│   ├── Models/

│   ├── Repositories/

│   ├── Utilities/

│   ├── Validators/

│   ├── Program.cs

│   └── MyOfficeAccount.Api.csproj

├── MyOfficeAccountApi.sln

├── .gitignore

└── README.md

```



\## 4. 執行環境



\- .NET 10 SDK

\- SQL Server

\- SQL Server Management Studio（SSMS）

\- Windows PowerShell 5.1



本次開發使用 .NET SDK 10.0.404，並透過 dotnet CLI 進行編譯與啟動。



\## 5. 資料庫初始化



使用 SSMS 連線至 SQL Server，執行：



```text

Database/01\_Init.sql

```



初始化腳本會建立 Myoffice\_ACPD 資料庫及所需資料表。



| 資料表 | 用途 |

|---|---|

| dbo.MyOffice\_ACPD | 帳號主檔 |

| dbo.AccountIdempotencyKeys | 請求識別碼及原始新增內容 |

| dbo.AccountChangeLogs | 帳號異動紀錄 |



執行初始化腳本的資料庫帳號需具備必要的建庫及建表權限。



\## 6. 資料庫連線設定



使用環境變數提供資料庫連線資訊，不將實際帳號密碼提交至 Git。



環境變數名稱：



```text

ConnectionStrings\_\_DefaultConnection

```



Windows Authentication 範例：



```powershell

$env:ConnectionStrings\_\_DefaultConnection = "Server=localhost;Database=Myoffice\_ACPD;Integrated Security=True;Encrypt=True;TrustServerCertificate=True;"

```



SQL Server Authentication 範例：



```powershell

$env:ConnectionStrings\_\_DefaultConnection = "Server=localhost;Database=Myoffice\_ACPD;User ID=YOUR\_USER;Password=YOUR\_PASSWORD;Encrypt=True;TrustServerCertificate=True;"

```



請依實際 SQL Server 執行個體及認證方式調整。



TrustServerCertificate=True 僅作為本機開發與測試環境的設定範例。



\## 7. 啟動專案



於 Solution 根目錄執行：



```powershell

dotnet restore

dotnet build

```



設定開發環境：



```powershell

$env:ASPNETCORE\_ENVIRONMENT = "Development"

$env:DOTNET\_ENVIRONMENT = "Development"

```



啟動 API：



```powershell

dotnet run --project .\\MyOfficeAccount.Api --no-launch-profile --urls "http://localhost:5080"

```



Swagger：



http://localhost:5080/swagger/index.html



\## 8. API 端點



| Method | Endpoint | 功能 | 成功狀態碼 |

|---|---|---|---|

| POST | /api/myofficeacpd | 新增帳號 | 201、200 |

| GET | /api/myofficeacpd/{id} | 單筆查詢 | 200 |

| GET | /api/myofficeacpd | 清單查詢 | 200 |

| PUT | /api/myofficeacpd/{id} | 更新帳號 | 200 |

| DELETE | /api/myofficeacpd/{id} | 刪除帳號 | 204 |



新增帳號 Header 範例：



```http

Content-Type: application/json

Idempotency-Key: create-demo-01

```



Request Body：



```json

{

&#x20; "name": "Henry Lin",

&#x20; "email": "henry@example.com"

}

```



清單查詢範例：



```http

GET /api/myofficeacpd?name=Lin\&email=office

```



姓名與 Email 支援子字串查詢、ASCII 英文字母不區分大小寫，以及 AND 組合條件。



\## 9. Idempotency-Key 設計



使用獨立的 AccountIdempotencyKeys 資料表保存：



\- IdempotencyKey

\- AccountId

\- OriginalName

\- OriginalEmail

\- CreatedAt



IdempotencyKey 使用 Primary Key 與區分大小寫的 Binary Collation。



首次收到有效請求時，在同一個 SQL Transaction 中新增帳號及請求識別碼。



後續收到相同 Key 時，將正規化後的輸入資料與首次成功新增的內容比較。



| 情境 | 處理結果 |

|---|---|

| 首次有效請求 | 新增帳號，回傳 201 |

| 相同 Key、相同原始內容 | 回傳目前帳號資料及 200 |

| 相同 Key、不同內容 | 回傳 409 |

| 無效輸入 | 回傳 400，不消耗 Key |

| 帳號刪除後重送原 Key | 回傳 409 |



選擇獨立資料表的原因：



1\. 請求識別碼可持久化保存，不依賴應用程式記憶體。

2\. 可保存首次新增內容，不受後續帳號編輯影響。

3\. 帳號與識別碼可透過 Transaction 維持資料一致性。

4\. 帳號刪除後仍能保留原識別碼，避免重複建立。



\## 10. Transaction 與異動紀錄



更新帳號時，先取得原始資料並比較姓名與 Email。



若資料有變更，使用同一個 SQL Connection 與 SqlTransaction 執行：



1\. 更新帳號主檔。

2\. 新增帳號異動紀錄。

3\. Commit Transaction。

4\. 回傳 HTTP 200。



若任一資料庫操作失敗，執行 Rollback，並回傳 HTTP 500。



異動紀錄包含帳號 ID、變更前後的姓名、變更前後的 Email 及異動時間。



若 PUT 內容與目前資料相同，則回傳 200，不新增異動紀錄。



\## 11. 邏輯刪除



使用 IsDeleted 欄位實作 Soft Delete。



刪除後：



\- 單筆查詢回傳 404。

\- 更新與再次刪除回傳 404。

\- 清單查詢排除已刪除帳號。

\- 保留原本的 Idempotency-Key。

\- 使用原 Key 重送新增請求回傳 409。



\## 12. 安全性與錯誤處理



本專案針對本題適用的安全風險實作以下措施：



\- 驗證姓名、Email 與 Idempotency-Key。

\- 使用 Dapper 參數化查詢，降低 SQL Injection 風險。

\- 使用環境變數提供資料庫連線資訊。

\- 使用 Exception Middleware 統一處理未預期的例外。

\- 詳細例外資訊記錄於服務端。

\- 不向用戶端回傳 SQL 語法、連線資訊及 Stack Trace。



錯誤回應範例：



```json

{

&#x20; "message": "Account not found."

}

```



\## 13. 自動化測試



測試腳本：



```text

Tests/Verify-Api.ps1

```



先啟動 API，再開啟另一個 Windows PowerShell 視窗，設定相同的資料庫連線環境變數，並於 Solution 根目錄執行：



```powershell

powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\\Tests\\Verify-Api.ps1

```



測試腳本使用實際 HTTP 請求與 SQL Server 查詢進行 Assertion。



每次執行產生獨立 Run ID，使用合成測試資料，不需要清空既有資料。



測試成功時結束代碼為 0，失敗時為 1。



\### 實際測試結果



測試日期：2026-12-15



Run ID：ab0ff22018f1



| 測試群組 | 結果 |

|---|---|

| Create and Location GET | PASS |

| Idempotency replay | PASS |

| Idempotency conflict | PASS |

| Invalid email and corrected retry | PASS |

| Missing and invalid key | PASS |

| Update and GET | PASS |

| Same-value PUT and change log | PASS |

| Invalid PUT preserves data | PASS |

| Replay compares original content | PASS |

| List and combined filters | PASS |

| Transaction rollback | PASS |

| Delete and subsequent 404 | PASS |

| Replay after delete | PASS |



實際執行結果：



```text

ALL TEST GROUPS PASSED: 13

Run ID: ab0ff22018f1

```



\### Rollback 測試方式



測試腳本會暫時在 AccountChangeLogs 建立 CHECK Constraint，使指定測試帳號的異動紀錄寫入失敗。



預期 API 回傳 HTTP 500，並透過新的資料庫連線驗證：



\- 帳號姓名維持原值。

\- Email 維持原值。

\- 異動紀錄筆數不變。



測試結束後透過 finally 移除暫時約束。本次測試已通過，且腳本已回報約束移除完成。



此測試需具備 ALTER TABLE 權限，僅應在測試資料庫執行。



\## 14. API 重啟持久化驗證



目前狀態：已提供重現步驟，尚未記錄實際驗證結果。



在 API 執行期間，於另一個 PowerShell 視窗執行：



```powershell

$url = "http://localhost:5080/api/myofficeacpd"

$key = "restart-" + \[Guid]::NewGuid().ToString("N")

$headers = @{ "Idempotency-Key" = $key }



$body = @{

&#x20;   name = "Restart Test $key"

&#x20;   email = "restart@example.com"

} | ConvertTo-Json



$first = Invoke-WebRequest -Uri $url -Method POST -Headers $headers -ContentType "application/json" -Body $body -UseBasicParsing



if ($first.StatusCode -ne 201) {

&#x20;   throw "Expected HTTP 201"

}



$firstAccount = $first.Content | ConvertFrom-Json

```



停止 API，保留資料庫及原連線設定，再重新啟動：



```powershell

dotnet run --project .\\MyOfficeAccount.Api --no-launch-profile --urls "http://localhost:5080"

```



回到原本的測試視窗執行：



```powershell

$replay = Invoke-WebRequest -Uri $url -Method POST -Headers $headers -ContentType "application/json" -Body $body -UseBasicParsing



$replayAccount = $replay.Content | ConvertFrom-Json



if ($replay.StatusCode -ne 200 -or

&#x20;   $firstAccount.id -cne $replayAccount.id -or

&#x20;   $firstAccount.name -cne $replayAccount.name -or

&#x20;   $firstAccount.email -cne $replayAccount.email) {

&#x20;   throw "Restart verification failed"

}



Write-Host "\[PASS] Restart HTTP replay"

$key

```



於 SSMS 將下列 Key 替換為實際輸出的值：



```sql

USE Myoffice\_ACPD;



SELECT COUNT(\*) AS KeyCount

FROM dbo.AccountIdempotencyKeys

WHERE IdempotencyKey = 'YOUR\_TEST\_KEY';



SELECT COUNT(\*) AS AccountCount

FROM dbo.MyOffice\_ACPD A

INNER JOIN dbo.AccountIdempotencyKeys K

&#x20;   ON A.ACPD\_SID = K.AccountId

WHERE K.IdempotencyKey = 'YOUR\_TEST\_KEY';

```



預期 HTTP 200、相同帳號 ID、KeyCount = 1、AccountCount = 1。



\## 15. 實作限制與後續改善



本專案依本次技術測驗範圍實作。



\- 目前以循序請求為驗收範圍，尚未針對多執行緒同時送出相同 Idempotency-Key 實作完整的競爭處理與重試機制。

\- Idempotency-Key 與邏輯刪除資料會持續保存，尚未實作正式環境的資料保留與封存政策。

\- 帳號 ID 使用亂數產生及資料庫 Primary Key 保證唯一性，尚未實作極低機率 ID 碰撞時的自動重試。

\- 清單查詢尚未加入分頁機制，大量資料時可進一步評估索引與查詢效能。

\- 尚未加入正式環境的 Authentication、Authorization 與 Rate Limiting。

\- 自動化測試保留合成資料，建議使用獨立測試資料庫執行。



\## 16. AI 工具使用說明



本次技術測驗使用 ChatGPT 協助：



\- 分析題目需求與規劃實作順序。

\- 資料庫結構與 API 架構設計。

\- 產生及調整 C#、SQL 與 PowerShell 程式碼。

\- 協助排查編譯及測試腳本問題。

\- 整理 README 與測試說明。



驗證方式：



\- 使用 dotnet CLI 實際編譯專案。

\- 使用 HTTP 請求驗證 API 狀態碼與回應內容。

\- 使用 SQL Server 查詢驗證實際資料寫入結果。

\- 使用 CHECK Constraint 模擬異動紀錄寫入失敗，驗證 Transaction Rollback。

\- 實際執行自動化測試，確認 13 組測試全部通過。



開發過程中曾遇到 Windows PowerShell 5.1 無法正確取得非 2xx 回應內容的問題，透過補充讀取 HTTP Response Stream 的方式修正，並重新執行完整測試確認結果。



\## 17. 作者



呂百翔



2026-12-15

