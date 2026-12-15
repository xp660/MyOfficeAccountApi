using Microsoft.AspNetCore.Mvc;
using MyOfficeAccount.Api.DTOs;
using MyOfficeAccount.Api.Models;
using MyOfficeAccount.Api.Repositories;
using MyOfficeAccount.Api.Validators;

namespace MyOfficeAccount.Api.Controllers
{
    [ApiController]
    [Route("api/myofficeacpd")]
    public class MyOfficeAcpdController : ControllerBase
    {
        private readonly IAccountRepository _repository;

        public MyOfficeAcpdController(
            IAccountRepository repository)
        {
            _repository = repository;
        }

        // ========================================
        // 1. 新增帳號
        // POST /api/myofficeacpd
        // ========================================
        [HttpPost]
        public async Task<IActionResult> Create(
            [FromHeader(Name = "Idempotency-Key")] string? key,
            [FromBody] AccountRequest? request)
        {
            // 驗證 Idempotency-Key
            if (!Request.Headers.TryGetValue(
                    "Idempotency-Key", out var headerValues)
                || headerValues.Count != 1
                || !AccountValidator.IsValidIdempotencyKey(key))
            {
                return BadRequest(
                    new ApiError("Invalid Idempotency-Key."));
            }

            // 驗證並正規化輸入資料
            if (!AccountValidator.TryNormalize(
                    request,
                    out var name,
                    out var email,
                    out var error))
            {
                return BadRequest(new ApiError(error));
            }

            var result = await _repository.CreateAsync(
                key!,
                name,
                email);

            switch (result.Status)
            {
                case CreateAccountStatus.Created:

                    return CreatedAtAction(
                        nameof(GetById),
                        new { id = result.Account!.Id },
                        AccountResponse.From(result.Account!));

                case CreateAccountStatus.Replay:

                    return Ok(
                        AccountResponse.From(result.Account!));

                case CreateAccountStatus.Conflict:

                    return Conflict(
                        new ApiError(
                            "Idempotency-Key conflict."));

                default:

                    throw new System.InvalidOperationException(
                        "Unexpected create account result.");
            }
        }

        // ========================================
        // 2. 單筆查詢
        // GET /api/myofficeacpd/{id}
        // ========================================
        [HttpGet("{id}")]
        public async Task<IActionResult> GetById(string id)
        {
            var account =
                await _repository.GetByIdAsync(id);

            if (account is null)
            {
                return NotFound(
                    new ApiError("Account not found."));
            }

            return Ok(AccountResponse.From(account));
        }



        // ========================================
        // 3. 清單與條件查詢
        // GET /api/myofficeacpd
        // ========================================
        [HttpGet]
        public async Task<IActionResult> GetAll(
            [FromQuery] string? name,
            [FromQuery] string? email)
        {
            var accounts =
                await _repository.GetAllAsync(name, email);

            var response = accounts
                .Select(AccountResponse.From)
                .ToList();

            return Ok(response);
        }


        // ========================================
        // 4. 更新帳號
        // PUT /api/myofficeacpd/{id}
        // ========================================
        [HttpPut("{id}")]
        public async Task<IActionResult> Update(
            string id,
            [FromBody] AccountRequest? request)
        {
            if (!AccountValidator.TryNormalize(
                    request,
                    out var name,
                    out var email,
                    out var error))
            {
                return BadRequest(new ApiError(error));
            }

            var account = await _repository.UpdateAsync(
                id,
                name,
                email);

            if (account is null)
            {
                return NotFound(
                    new ApiError("Account not found."));
            }

            return Ok(AccountResponse.From(account));
        }


        // ========================================
        // 5. 刪除帳號
        // DELETE /api/myofficeacpd/{id}
        // ========================================
        [HttpDelete("{id}")]
        public async Task<IActionResult> Delete(string id)
        {
            bool deleted =
                await _repository.DeleteAsync(id);

            if (!deleted)
            {
                return NotFound(
                    new ApiError("Account not found."));
            }

            return NoContent();
        }


    }
}
