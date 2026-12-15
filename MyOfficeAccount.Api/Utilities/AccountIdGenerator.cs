using System.Security.Cryptography;

namespace MyOfficeAccount.Api.Utilities
{
    public static class AccountIdGenerator
    {
        public static string Generate()
        {
            byte[] bytes = RandomNumberGenerator.GetBytes(10);

            return Convert.ToHexString(bytes);
        }
    }
}
