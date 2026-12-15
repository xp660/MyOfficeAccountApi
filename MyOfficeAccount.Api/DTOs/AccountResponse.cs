using MyOfficeAccount.Api.Models;

namespace MyOfficeAccount.Api.DTOs
{
    public class AccountResponse
    {
        public string Id { get; set; } = string.Empty;

        public string Name { get; set; } = string.Empty;

        public string Email { get; set; } = string.Empty;

        public static AccountResponse From(Account account)
        {
            return new AccountResponse
            {
                Id = account.Id,
                Name = account.Name,
                Email = account.Email
            };
        }
    }
}
