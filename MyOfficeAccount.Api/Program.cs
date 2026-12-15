using Microsoft.AspNetCore.Mvc;
using MyOfficeAccount.Api.DTOs;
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
