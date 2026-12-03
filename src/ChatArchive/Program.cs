using Microsoft.Data.SqlClient;
using System.Data;
using System.Net;
using System.Net.Http.Json;

var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("Chats") ?? throw new InvalidOperationException("Set ConnectionStrings__Chats");
builder.WebHost.UseUrls("http://127.0.0.1:5087", "http://127.0.0.1:5088");
builder.Services.AddHttpClient("vendor", c => c.BaseAddress = new Uri("http://127.0.0.1:5088"))
    .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false, UseProxy = false });
var app = builder.Build();
var facade = 0;
app.Use(async (ctx, next) => {
    if (ctx.Connection.LocalPort == 5087 && ctx.Request.Path.StartsWithSegments("/api")) {
        var path = ctx.Request.Path.Value ?? "";
        bool local = ctx.Request.Method == "GET" && (path == "/api/chats/search" || (path.StartsWith("/api/chats/") && long.TryParse(path[11..], out _)));
        if (Volatile.Read(ref facade) == 1 && local) { ctx.Response.Headers["X-Backend"] = "facade"; await next(ctx); return; }
        using var request = new HttpRequestMessage(new HttpMethod(ctx.Request.Method), new Uri("http://127.0.0.1:5088" + path + ctx.Request.QueryString));
        using var response = await ctx.RequestServices.GetRequiredService<IHttpClientFactory>().CreateClient("vendor").SendAsync(request, ctx.RequestAborted);
        ctx.Response.StatusCode = (int)response.StatusCode;
        ctx.Response.ContentType = response.Content.Headers.ContentType?.ToString() ?? "application/json";
        ctx.Response.Headers["X-Backend"] = "vendor";
        await response.Content.CopyToAsync(ctx.Response.Body, ctx.RequestAborted);
        return;
    }
    await next(ctx);
});
app.MapGet("/", (HttpContext ctx) => ctx.Connection.LocalPort == 5087 ? Results.Content(File.ReadAllText(Path.Combine(app.Environment.ContentRootPath,"index.html")), "text/html; charset=utf-8") : Results.NotFound());
app.MapPost("/lab/mode/{mode}", (string mode, HttpContext ctx) => {
    if (ctx.Connection.LocalPort != 5087) return Results.NotFound();
    if (mode != "facade" && mode != "vendor") return Results.BadRequest();
    Interlocked.Exchange(ref facade, mode == "facade" ? 1 : 0);
    return Results.Ok(new { mode });
});
app.MapGet("/api/status", () => Results.Ok(new { service = "vendor", status = "ok" }));
app.MapGet("/api/chats/search", async (string? q, long? id, int? customer, HttpContext ctx, CancellationToken ct) => {
    if (q?.Length > 200) return Results.BadRequest();
    return Results.Ok(await Read(ctx, q, id, customer, ct));
});
app.MapGet("/api/chats/{id:long}", async (long id, HttpContext ctx, CancellationToken ct) => {
    var rows = await Read(ctx, null, id, null, ct);
    return rows.Count == 0 ? Results.NotFound() : Results.Ok(rows[0]);
});
await app.RunAsync();

async Task<List<Chat>> Read(HttpContext ctx, string? q, long? id, int? customer, CancellationToken ct) {
    var source = ctx.Connection.LocalPort == 5087 ? "dbo.vChatSearch" : "dbo.Chats";
    await using var cn = new SqlConnection(cs);
    await cn.OpenAsync(ct);
    await using var tx = (SqlTransaction)await cn.BeginTransactionAsync(IsolationLevel.Snapshot, ct);
    await using var cmd = cn.CreateCommand();
    cmd.Transaction = tx;
    cmd.CommandText = $"SELECT TOP(100) ChatID,CustomerID,CreatedAt,Subject,Message FROM {source} WHERE (@id IS NULL OR ChatID=@id) AND (@customer IS NULL OR CustomerID=@customer) AND (@q IS NULL OR CHARINDEX(@q,Subject)>0 OR CHARINDEX(@q,Message)>0) ORDER BY CreatedAt DESC,ChatID DESC OPTION(RECOMPILE);";
    cmd.Parameters.Add("@id",SqlDbType.BigInt).Value=(object?)id??DBNull.Value;
    cmd.Parameters.Add("@customer",SqlDbType.Int).Value=(object?)customer??DBNull.Value;
    cmd.Parameters.Add("@q",SqlDbType.NVarChar,200).Value=(object?)q??DBNull.Value;
    var list = new List<Chat>();
    await using(var r=await cmd.ExecuteReaderAsync(ct)) {
        while(await r.ReadAsync(ct)) list.Add(new Chat(r.GetInt64(0),r.GetInt32(1),r.GetDateTime(2),r.GetString(3),r.GetString(4)));
    }
    await tx.CommitAsync(ct);
    return list;
}
record Chat(long ChatId,int CustomerId,DateTime CreatedAt,string Subject,string Message);
