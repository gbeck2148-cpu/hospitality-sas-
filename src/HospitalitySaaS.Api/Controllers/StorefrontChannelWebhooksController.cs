using System.Text.Json;
using System.Security.Cryptography;
using System.Text;
using HospitalitySaaS.Api.Storefront;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace HospitalitySaaS.Api.Controllers;

[ApiController]
[Route("api/v1/webhooks/storefront-channels")]
[AllowAnonymous]
public sealed class StorefrontChannelWebhooksController : ControllerBase
{
    private readonly StorefrontChannelWebhookService _service;

    public StorefrontChannelWebhooksController(StorefrontChannelWebhookService service)
    {
        _service = service;
    }

    [HttpPost("{connectionId:guid}/orders")]
    [RequestSizeLimit(256_000)]
    public async Task<IActionResult> ReceiveOrder(
        Guid connectionId,
        [FromHeader(Name = "X-Storefront-Webhook-Secret")] string? webhookSecret,
        [FromBody] StorefrontChannelOrderWebhook? order,
        CancellationToken ct)
    {
        var result = await _service.ReceiveOrderAsync(connectionId, webhookSecret, order, ct);
        if (result.Unauthorized)
            return Unauthorized(new { error = result.Error });
        if (!result.Accepted)
            return BadRequest(new { error = result.Error });
        return Accepted(new { receiptId = result.ReceiptId, status = result.Status });
    }

    [HttpPost("{connectionId:guid}/bolt/orders")]
    [RequestSizeLimit(256_000)]
    public async Task<IActionResult> ReceiveBoltOrder(
        Guid connectionId,
        [FromHeader(Name = "X-Storefront-Webhook-Secret")] string? webhookSecret,
        [FromHeader(Name = "Authorization")] string? authorization,
        [FromBody] JsonElement payload,
        CancellationToken ct)
    {
        webhookSecret ??= ReadBasicPassword(authorization);
        var result = await _service.ReceiveBoltNewOrderAsync(
            connectionId, webhookSecret, payload, ct);
        if (result.Unauthorized)
            return Unauthorized(new { error = result.Error });
        if (!result.Accepted)
            return BadRequest(new { error = result.Error });
        return Ok(new { received = true, receiptId = result.ReceiptId, status = result.Status });
    }

    [HttpPost("{connectionId:guid}/bolt/cancellations")]
    [RequestSizeLimit(256_000)]
    public async Task<IActionResult> ReceiveBoltCancellation(
        Guid connectionId,
        [FromHeader(Name = "X-Storefront-Webhook-Secret")] string? webhookSecret,
        [FromHeader(Name = "Authorization")] string? authorization,
        [FromBody] JsonElement payload,
        CancellationToken ct)
    {
        webhookSecret ??= ReadBasicPassword(authorization);
        var result = await _service.ReceiveBoltCancelOrderAsync(
            connectionId, webhookSecret, payload, ct);
        if (result.Unauthorized)
            return Unauthorized(new { error = result.Error });
        if (!result.Accepted)
            return BadRequest(new { error = result.Error });
        return Ok(new { received = true, receiptId = result.ReceiptId, status = result.Status });
    }

    [HttpGet("{connectionId:guid}/whatsapp")]
    [RequestSizeLimit(256_000)]
    public IActionResult VerifyWhatsApp(
        Guid connectionId,
        [FromQuery(Name = "hub.mode")] string? mode,
        [FromQuery(Name = "hub.verify_token")] string? verifyToken,
        [FromQuery(Name = "hub.challenge")] string? challenge,
        [FromServices] IConfiguration configuration)
    {
        var expected = configuration["WhatsApp:VerifyToken"];
        return mode == "subscribe" && !string.IsNullOrWhiteSpace(expected)
            && string.Equals(verifyToken, expected, StringComparison.Ordinal)
            ? Ok(challenge)
            : Unauthorized(new { error = "WhatsApp webhook verification failed." });
    }

    [HttpPost("{connectionId:guid}/whatsapp")]
    [RequestSizeLimit(256_000)]
    public async Task<IActionResult> ReceiveWhatsApp(
        Guid connectionId,
        [FromHeader(Name = "X-Hub-Signature-256")] string? signature,
        CancellationToken ct,
        [FromServices] IConfiguration configuration)
    {
        var appSecret = configuration["WhatsApp:AppSecret"];
        HttpContext.Request.EnableBuffering();
        HttpContext.Request.Body.Position = 0;
        using var reader = new StreamReader(
            HttpContext.Request.Body,
            Encoding.UTF8,
            detectEncodingFromByteOrderMarks: false,
            leaveOpen: true);
        var body = await reader.ReadToEndAsync(ct);
        HttpContext.Request.Body.Position = 0;

        if (!string.IsNullOrWhiteSpace(appSecret))
        {
            if (string.IsNullOrWhiteSpace(signature)
                || !signature.StartsWith("sha256=", StringComparison.OrdinalIgnoreCase))
                return Unauthorized(new { error = "Invalid WhatsApp webhook signature." });
            var provided = signature["sha256=".Length..];
            var actual = Convert.ToHexString(
                HMACSHA256.HashData(Encoding.UTF8.GetBytes(appSecret), Encoding.UTF8.GetBytes(body))).ToLowerInvariant();
            if (!CryptographicOperations.FixedTimeEquals(
                    Encoding.ASCII.GetBytes(provided),
                    Encoding.ASCII.GetBytes(actual)))
                return Unauthorized(new { error = "Invalid WhatsApp webhook signature." });
        }

        using var document = JsonDocument.Parse(body);
        var payload = document.RootElement.Clone();
        var result = await _service.ReceiveWhatsAppWebhookAsync(connectionId, payload, ct);
        return result.Accepted
            ? Ok(new { received = true, receipts = result.ReceiptIds })
            : BadRequest(new { error = result.Error });
    }

    private static string? ReadBasicPassword(string? authorization)
    {
        if (string.IsNullOrWhiteSpace(authorization)
            || !authorization.StartsWith("Basic ", StringComparison.OrdinalIgnoreCase))
            return null;
        try
        {
            var encoded = authorization["Basic ".Length..].Trim();
            var decoded = System.Text.Encoding.UTF8.GetString(Convert.FromBase64String(encoded));
            var separator = decoded.IndexOf(':');
            return separator >= 0 ? decoded[(separator + 1)..] : null;
        }
        catch (FormatException)
        {
            return null;
        }
    }
}
