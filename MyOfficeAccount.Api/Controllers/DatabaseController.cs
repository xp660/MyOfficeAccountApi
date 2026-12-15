using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Dapper;


namespace MyOfficeAccount.Api.Controllers
{
    [ApiController]
    [Route("api/[controller]")]
    public class DatabaseController : ControllerBase
    {

        private readonly IConfiguration _configuration;
        private readonly ILogger<DatabaseController> _logger;

        public DatabaseController(
           IConfiguration configuration,
           ILogger<DatabaseController> logger)
        {
            _configuration = configuration;
            _logger = logger;
        }

        [HttpGet("test")]
        public async Task<IActionResult> Test()
        {
            try
            {
                var connectionString =
                    _configuration.GetConnectionString(
                        "DefaultConnection")
                    ?? throw new InvalidOperationException(
                        "Connection string not configured.");

                await using var connection =
                    new SqlConnection(connectionString);

                await connection.OpenAsync();

                var databaseName =
                    await connection.ExecuteScalarAsync<string>(
                        "SELECT DB_NAME()");

                var accountCount =
                    await connection.ExecuteScalarAsync<int>(
                        "SELECT COUNT(*) FROM dbo.MyOffice_ACPD");

                var keyCount =
                    await connection.ExecuteScalarAsync<int>(
                        "SELECT COUNT(*) FROM dbo.AccountIdempotencyKeys");

                var logCount =
                    await connection.ExecuteScalarAsync<int>(
                        "SELECT COUNT(*) FROM dbo.AccountChangeLogs");

                return Ok(new
                {
                    success = true,
                    databaseName,
                    accountCount,
                    keyCount,
                    logCount
                });
            }
            catch (Exception ex)
            {
                _logger.LogError(
                    ex, "Database connection test failed.");

                return StatusCode(500, new
                {
                    message = "Database connection test failed."
                });
            }
        }

    }
}
