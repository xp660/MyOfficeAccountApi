using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using MyOfficeAccount.Api.DTOs;
using MyOfficeAccount.Api.Middleware;
using MyOfficeAccount.Api.Repositories;

var builder = WebApplication.CreateBuilder(args);


// Controller 與統一輸入錯誤格式
builder.Services.AddControllers()
    .ConfigureApiBehaviorOptions(options =>
    {
        options.InvalidModelStateResponseFactory = context =>
        {
            return new BadRequestObjectResult(
                new ApiError("Invalid request body."));
        };
    });


// Swagger
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();


// Dependency Injection
builder.Services.AddSingleton<SqlConnectionFactory>();

builder.Services.AddScoped<
    IAccountRepository,
    DapperAccountRepository>();



var app = builder.Build();


// 全域例外處理
app.UseMiddleware<ExceptionMiddleware>();

// 處理沒有 Response Body 的 HTTP 錯誤
app.UseStatusCodePages(async context =>
{
    var response = context.HttpContext.Response;

    var message = response.StatusCode switch
    {
        400 => "Bad request.",
        404 => "Resource not found.",
        405 => "Method not allowed.",
        409 => "Conflict.",
        415 => "Unsupported media type.",
        500 => "Internal server error.",
        _ => "Request failed."
    };

    await response.WriteAsJsonAsync(
        new ApiError(message));
});



// Swagger
if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI();
}



// Configure the HTTP request pipeline.

app.UseHttpsRedirection();

app.UseAuthorization();

app.MapControllers();

app.Run();
