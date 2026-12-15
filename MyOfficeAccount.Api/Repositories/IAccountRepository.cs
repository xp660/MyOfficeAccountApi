using MyOfficeAccount.Api.Models;

namespace MyOfficeAccount.Api.Repositories
{
    public interface IAccountRepository
    {
        Task<CreateAccountResult> CreateAsync(
            string key,
            string name,
            string email);

        Task<Account?> GetByIdAsync(string id);

        Task<IEnumerable<Account>> GetAllAsync(
            string? name,
            string? email);

        Task<Account?> UpdateAsync(
            string id,
            string name,
            string email);

        Task<bool> DeleteAsync(string id);
    }
}
