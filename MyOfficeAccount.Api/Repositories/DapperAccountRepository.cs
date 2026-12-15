using Dapper;
using Microsoft.Data.SqlClient;
using MyOfficeAccount.Api.Models;
using MyOfficeAccount.Api.Utilities;

namespace MyOfficeAccount.Api.Repositories
{
    public class DapperAccountRepository : IAccountRepository
    {
        private readonly SqlConnectionFactory _connectionFactory;


        public DapperAccountRepository(
            SqlConnectionFactory connectionFactory)
        {
            _connectionFactory = connectionFactory;
        }

        // Idempotency-Key 查詢結果
        private class IdempotencyRecord
        {
            public string AccountId { get; set; } = string.Empty;

            public string OriginalName { get; set; } = string.Empty;

            public string OriginalEmail { get; set; } = string.Empty;
        }

        // 確保查詢 ID 格式正確
        private static bool IsValidId(string id)
        {
            return id.Length == 20 &&
                id.All(c =>
                    (c >= 'A' && c <= 'Z') ||
                    (c >= '0' && c <= '9'));
        }


        // ========================================
        // 1. 新增帳號 + Idempotency-Key
        // ========================================
        public async Task<CreateAccountResult> CreateAsync(
            string key,
            string name,
            string email)
        {
            await using var connection =
                _connectionFactory.CreateConnection();

            await connection.OpenAsync();

            await using var transaction =
                (SqlTransaction)await connection.BeginTransactionAsync();

            try
            {
                // 查詢 Key 是否已使用
                const string keySql = """
                SELECT
                    AccountId,
                    OriginalName,
                    OriginalEmail
                FROM dbo.AccountIdempotencyKeys
                WHERE IdempotencyKey = @Key;
                """;

                var existingKey =
                    await connection.QuerySingleOrDefaultAsync
                        <IdempotencyRecord>(
                            keySql,
                            new { Key = key },
                            transaction);

                if (existingKey is not null)
                {
                    // 比較首次新增的原始內容，區分大小寫
                    bool sameContent =
                        string.Equals(
                            existingKey.OriginalName,
                            name,
                            StringComparison.Ordinal)
                        &&
                        string.Equals(
                            existingKey.OriginalEmail,
                            email,
                            StringComparison.Ordinal);

                    if (!sameContent)
                    {
                        await transaction.CommitAsync();

                        return new CreateAccountResult(
                            CreateAccountStatus.Conflict,
                            null);
                    }

                    // 相同 Key、相同內容，查詢帳號目前資料
                    const string accountSql = """
                    SELECT
                        ACPD_SID AS Id,
                        ACPD_Cname AS Name,
                        ACPD_Email AS Email
                    FROM dbo.MyOffice_ACPD
                    WHERE ACPD_SID = @Id
                      AND IsDeleted = 0;
                    """;

                    var existingAccount =
                        await connection.QuerySingleOrDefaultAsync
                            <Account>(
                                accountSql,
                                new { Id = existingKey.AccountId },
                                transaction);

                    await transaction.CommitAsync();

                    // 帳號已刪除，不允許重新建立
                    if (existingAccount is null)
                    {
                        return new CreateAccountResult(
                            CreateAccountStatus.Conflict,
                            null);
                    }

                    // 合法重送
                    return new CreateAccountResult(
                        CreateAccountStatus.Replay,
                        existingAccount);
                }

                // 首次新增帳號
                var account = new Account
                {
                    Id = AccountIdGenerator.Generate(),
                    Name = name,
                    Email = email
                };

                const string insertAccountSql = """
                INSERT INTO dbo.MyOffice_ACPD
                (
                    ACPD_SID,
                    ACPD_Cname,
                    ACPD_Email
                )
                VALUES
                (
                    @Id,
                    @Name,
                    @Email
                );
                """;

                await connection.ExecuteAsync(
                    insertAccountSql,
                    account,
                    transaction);

                // 保存首次新增時的 Key 與原始內容
                const string insertKeySql = """
                INSERT INTO dbo.AccountIdempotencyKeys
                (
                    IdempotencyKey,
                    AccountId,
                    OriginalName,
                    OriginalEmail
                )
                VALUES
                (
                    @Key,
                    @AccountId,
                    @OriginalName,
                    @OriginalEmail
                );
                """;

                await connection.ExecuteAsync(
                    insertKeySql,
                    new
                    {
                        Key = key,
                        AccountId = account.Id,
                        OriginalName = name,
                        OriginalEmail = email
                    },
                    transaction);

                // 帳號與 Key 一起提交
                await transaction.CommitAsync();

                return new CreateAccountResult(
                    CreateAccountStatus.Created,
                    account);
            }
            catch
            {
                await transaction.RollbackAsync();

                throw;
            }
        }


        // ========================================
        // 2. 單筆查詢
        // ========================================
        public async Task<Account?> GetByIdAsync(string id)
        {
            if (!IsValidId(id))
            {
                return null;
            }

            await using var connection =
                _connectionFactory.CreateConnection();

            const string sql = """
            SELECT
                ACPD_SID AS Id,
                ACPD_Cname AS Name,
                ACPD_Email AS Email
            FROM dbo.MyOffice_ACPD
            WHERE ACPD_SID = @Id
              AND IsDeleted = 0;
            """;

            return await connection
                .QuerySingleOrDefaultAsync<Account>(
                    sql,
                    new { Id = id });
        }


        // ========================================
        // 3. 清單與條件查詢
        // ========================================
        public async Task<IEnumerable<Account>> GetAllAsync(
            string? name,
            string? email)
        {
            name = name?.Trim();
            email = email?.Trim();

            if (string.IsNullOrEmpty(name))
            {
                name = null;
            }

            if (string.IsNullOrEmpty(email))
            {
                email = null;
            }

            await using var connection =
                _connectionFactory.CreateConnection();

            const string sql = """
            SELECT
                ACPD_SID AS Id,
                ACPD_Cname AS Name,
                ACPD_Email AS Email
            FROM dbo.MyOffice_ACPD
            WHERE IsDeleted = 0
              AND
              (
                  @Name IS NULL
                  OR CHARINDEX(
                      @Name,
                      ACPD_Cname COLLATE Latin1_General_100_CI_AS
                  ) > 0
              )
              AND
              (
                  @Email IS NULL
                  OR CHARINDEX(
                      @Email,
                      ACPD_Email COLLATE Latin1_General_100_CI_AS
                  ) > 0
              );
            """;

            return await connection.QueryAsync<Account>(
                sql,
                new
                {
                    Name = name,
                    Email = email
                });
        }


        // ========================================
        // 4. 更新帳號 + 異動紀錄 Transaction
        // ========================================
        public async Task<Account?> UpdateAsync(
            string id,
            string name,
            string email)
        {
            if (!IsValidId(id))
            {
                return null;
            }

            await using var connection =
                _connectionFactory.CreateConnection();

            await connection.OpenAsync();

            await using var transaction =
                (SqlTransaction)await connection.BeginTransactionAsync();

            try
            {
                // 取得更新前的帳號資料
                const string selectSql = """
                SELECT
                    ACPD_SID AS Id,
                    ACPD_Cname AS Name,
                    ACPD_Email AS Email
                FROM dbo.MyOffice_ACPD
                WHERE ACPD_SID = @Id
                  AND IsDeleted = 0;
                """;

                var oldAccount =
                    await connection.QuerySingleOrDefaultAsync<Account>(
                        selectSql,
                        new { Id = id },
                        transaction);

                // 帳號不存在或已刪除
                if (oldAccount is null)
                {
                    await transaction.CommitAsync();

                    return null;
                }

                // 比較資料是否真的有變動
                bool hasChanged =
                    !string.Equals(
                        oldAccount.Name,
                        name,
                        StringComparison.Ordinal)
                    ||
                    !string.Equals(
                        oldAccount.Email,
                        email,
                        StringComparison.Ordinal);

                // 相同資料不更新，也不寫異動紀錄
                if (!hasChanged)
                {
                    await transaction.CommitAsync();

                    return oldAccount;
                }

                // 更新帳號
                const string updateSql = """
                UPDATE dbo.MyOffice_ACPD
                SET
                    ACPD_Cname = @Name,
                    ACPD_Email = @Email
                WHERE ACPD_SID = @Id
                  AND IsDeleted = 0;
                """;

                await connection.ExecuteAsync(
                    updateSql,
                    new
                    {
                        Id = id,
                        Name = name,
                        Email = email
                    },
                    transaction);

                // 寫入異動紀錄
                const string logSql = """
                INSERT INTO dbo.AccountChangeLogs
                (
                    AccountId,
                    OldName,
                    NewName,
                    OldEmail,
                    NewEmail
                )
                VALUES
                (
                    @AccountId,
                    @OldName,
                    @NewName,
                    @OldEmail,
                    @NewEmail
                );
                """;

                await connection.ExecuteAsync(
                    logSql,
                    new
                    {
                        AccountId = id,
                        OldName = oldAccount.Name,
                        NewName = name,
                        OldEmail = oldAccount.Email,
                        NewEmail = email
                    },
                    transaction);

                // 兩個 SQL 都成功才提交
                await transaction.CommitAsync();

                return new Account
                {
                    Id = id,
                    Name = name,
                    Email = email
                };
            }
            catch
            {
                // 異動紀錄失敗時，帳號更新也會回滾
                await transaction.RollbackAsync();

                throw;
            }
        }


        // ========================================
        // 5. 邏輯刪除
        // ========================================
        public async Task<bool> DeleteAsync(string id)
        {
            if (!IsValidId(id))
            {
                return false;
            }

            await using var connection =
                _connectionFactory.CreateConnection();

            const string sql = """
            UPDATE dbo.MyOffice_ACPD
            SET IsDeleted = 1
            WHERE ACPD_SID = @Id
              AND IsDeleted = 0;
            """;

            int affectedRows =
                await connection.ExecuteAsync(
                    sql,
                    new { Id = id });

            return affectedRows > 0;
        }

    }
}
