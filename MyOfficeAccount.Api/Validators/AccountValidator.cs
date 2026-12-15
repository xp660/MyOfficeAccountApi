using System.Text.RegularExpressions;
using MyOfficeAccount.Api.DTOs;

namespace MyOfficeAccount.Api.Validators
{
    public static class AccountValidator
    {
        public static bool TryNormalize(
        AccountRequest? request,
        out string name,
        out string email,
        out string error)
        {
            name = request?.Name?.Trim() ?? string.Empty;
            email = request?.Email?.Trim() ?? string.Empty;
            error = string.Empty;

            // 1. Name 長度驗證
            if (name.Length < 1 || name.Length > 60)
            {
                error = "Name must contain 1 to 60 characters.";
                return false;
            }

            // 2. Email 長度驗證
            if (email.Length < 1 || email.Length > 60)
            {
                error = "Email must contain 1 to 60 characters.";
                return false;
            }

            // 3. Email 不得含有空白
            if (email.Any(char.IsWhiteSpace))
            {
                error = "Email must not contain whitespace.";
                return false;
            }

            // 4. Email 必須恰好有一個 @
            int atIndex = email.IndexOf('@');

            if (atIndex <= 0 ||
                atIndex != email.LastIndexOf('@') ||
                atIndex == email.Length - 1)
            {
                error = "Invalid email format.";
                return false;
            }

            return true;
        }


        // 5. Idempotency-Key 驗證
        public static bool IsValidIdempotencyKey(string? key)
        {
            return key is not null &&
                   Regex.IsMatch(
                       key,
                       @"\A[A-Za-z0-9_-]{1,64}\z");
        }

    }
}
