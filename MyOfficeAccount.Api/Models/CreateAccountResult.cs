namespace MyOfficeAccount.Api.Models
{
    public enum CreateAccountStatus
    {
        Created,
        Replay,
        Conflict
    }

    public record CreateAccountResult(
        CreateAccountStatus Status,
        Account? Account
    );


}
