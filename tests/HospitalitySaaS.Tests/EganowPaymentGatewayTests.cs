using System.Net;
using System.Text;
using System.Text.Json;
using HospitalitySaaS.Infrastructure.Payments;
using Microsoft.Extensions.Logging;
using Xunit;

namespace HospitalitySaaS.Tests;

public class EganowPaymentGatewayTests
{
    [Theory]
    [InlineData("CARD", "CARDGATEWAY")]
    [InlineData("MOMO", "MTNGH")]
    public async Task CollectionAcceptsCardAndMomoPartners(string partnerType, string partnerCode)
    {
        var requests = new List<(string Path, string Body, string? Authorization, string? XAuth)>();
        HttpMethod? tokenMethod = null;
        var gateway = CreateGateway(request =>
        {
            if (request.RequestUri!.AbsolutePath == "/api/auth/token")
                tokenMethod = request.Method;
            var body = request.Content?.ReadAsStringAsync().GetAwaiter().GetResult() ?? string.Empty;
            requests.Add((request.RequestUri!.AbsolutePath, body,
                request.Headers.Authorization?.ToString(),
                request.Headers.TryGetValues("x-Auth", out var values) ? values.Single() : null));
            return request.RequestUri.AbsolutePath switch
            {
                "/api/auth/token" => JsonResponse("""{"developerJwtToken":"test-token","isSuccess":true}"""),
                "/api/vas/kyc" => JsonResponse("""{"isSuccess":true,"accountName":"Verified Name"}"""),
                "/api/transactions/card/collect" => JsonResponse("""{"Status":false,"Message":"Successfully Accepted Request","TransactionId":null}"""),
                "/api/transactions/collection" => JsonResponse("""{"Status":false,"Message":"Successfully Accepted Request","TransactionId":null}"""),
                _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
            };
        });

        var details = partnerType == "CARD"
            ? new EganowCollectionDetails(partnerCode, "4111111111111111", "Test User", null, 12, 35, "123", "test-transaction")
            : new EganowCollectionDetails(partnerCode, "0200664631", "Test User", null, TransactionId: "test-transaction");

        var result = await gateway.CreatePaymentIntentAsync(
            12.50m, "GHS", Guid.NewGuid(), Guid.NewGuid(), details, CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal("pending", result.Status);
        Assert.Equal("test-transaction", result.ProviderPaymentIntentId);
        Assert.Null(result.Error);
        var tokenRequest = Assert.Single(requests, request => request.Path == "/api/auth/token");
        Assert.Equal(HttpMethod.Get, tokenMethod);
        Assert.Equal("Basic " + Convert.ToBase64String(Encoding.UTF8.GetBytes("collection-user:collection-password")), tokenRequest.Authorization);
        Assert.Null(tokenRequest.XAuth);
        Assert.Equal(
            partnerType == "CARD"
                ? new[] { "/api/auth/token", "/api/transactions/card/collect" }
                : new[] { "/api/auth/token", "/api/vas/kyc", "/api/transactions/collection" },
            requests.Select(request => request.Path));
        var collectionRequest = Assert.Single(requests, request =>
            request.Path == (partnerType == "CARD"
                ? "/api/transactions/card/collect"
                : "/api/transactions/collection"));
        Assert.Contains($"\"paypartnerCode\":\"{partnerCode}\"", collectionRequest.Body);
        if (partnerType == "MOMO")
            Assert.Contains("\"accountNoOrCardNoOrMSISDN\":\"233200664631\"", collectionRequest.Body);
    }

    [Fact]
    public async Task CardCollectionUsesCardEndpointAndReturnsRedirectUrl()
    {
        var gateway = CreateGateway(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/auth/token" => JsonResponse("""{"developerJwtToken":"test-token","isSuccess":true}"""),
            "/api/transactions/card/collect" => JsonResponse(
                """{"transactionStatus":"AUTHENTICATION_IN_PROGRESS","redirectUrl":"<html>challenge</html>","transactionId":"card-reference"}"""),
            _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
        });

        var result = await gateway.CreatePaymentIntentAsync(
            1000m, "GHS", Guid.NewGuid(), Guid.NewGuid(),
            new EganowCollectionDetails(
                "CARDGATEWAY", "5123450000000008", "TEST PERSON", null,
                1, 39, "100", "card-reference"),
            CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal("authentication_in_progress", result.Status);
        Assert.Equal("card-reference", result.ProviderPaymentIntentId);
        Assert.Equal("<html>challenge</html>", result.RedirectHtml);
    }

    [Fact]
    public async Task GenericPaymentCollectionDetailsAreMappedForSubscriptionCollections()
    {
        var requests = new List<(string Path, string Body)>();
        IPaymentGateway gateway = CreateGateway(request =>
        {
            var body = request.Content?.ReadAsStringAsync().GetAwaiter().GetResult() ?? string.Empty;
            requests.Add((request.RequestUri!.AbsolutePath, body));
            return request.RequestUri.AbsolutePath switch
            {
                "/api/auth/token" => JsonResponse("""{"developerJwtToken":"test-token","isSuccess":true}"""),
                "/api/vas/kyc" => JsonResponse("""{"isSuccess":true,"accountName":"Verified Name"}"""),
                "/api/transactions/collection" => JsonResponse("""{"transactionStatus":"PENDING","transactionId":"subscription-reference"}"""),
                _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
            };
        });

        var result = await gateway.CreatePaymentIntentAsync(
            12.50m,
            "GHS",
            Guid.NewGuid(),
            Guid.NewGuid(),
            new PaymentCollectionDetails(
                "MTNGH",
                "0200664631",
                "Test User",
                Email: "test@example.test",
                Narration: "Subscription payment",
                TransactionId: "subscription-reference",
                Channel: "mobile_money"),
            CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal("pending", result.Status);
        Assert.Equal("subscription-reference", result.ProviderPaymentIntentId);
        Assert.Equal(
            new[] { "/api/auth/token", "/api/vas/kyc", "/api/transactions/collection" },
            requests.Select(request => request.Path));
        var collectionRequest = Assert.Single(requests, request => request.Path == "/api/transactions/collection");
        Assert.Contains("\"paypartnerCode\":\"MTNGH\"", collectionRequest.Body);
        Assert.Contains("\"accountNoOrCardNoOrMSISDN\":\"233200664631\"", collectionRequest.Body);
        Assert.Contains("\"accountName\":\"Verified Name\"", collectionRequest.Body);
        Assert.Contains("\"transactionId\":\"subscription-reference\"", collectionRequest.Body);
    }

    [Fact]
    public async Task CollectionSkipsKycForPartnerThatDoesNotSupportIt()
    {
        var paths = new List<string>();
        IPaymentGateway gateway = CreateGateway(request =>
        {
            paths.Add(request.RequestUri!.AbsolutePath);
            return request.RequestUri.AbsolutePath switch
            {
                "/api/auth/token" => JsonResponse("""{"developerJwtToken":"test-token","isSuccess":true}"""),
                "/api/transactions/collection" => JsonResponse("""{"transactionStatus":"PENDING","transactionId":"atgh-reference"}"""),
                _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
            };
        });

        var result = await gateway.CreatePaymentIntentAsync(
            10m, "GHS", Guid.NewGuid(), Guid.NewGuid(),
            new PaymentCollectionDetails("ATGH", "0200664631", "Test User", Channel: "mobile_money"),
            CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal(new[] { "/api/auth/token", "/api/transactions/collection" }, paths);
    }

    [Fact]
    public async Task CollectionRejectsInvalidGhanaMobileNumberBeforeSubmittingTransaction()
    {
        var submittedCollection = false;
        var gateway = CreateGateway(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/transactions/collection" => MarkCollectionSubmitted(),
            _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
        });

        var result = await gateway.CreatePaymentIntentAsync(
            10m, "GHS", Guid.NewGuid(), Guid.NewGuid(),
            new EganowCollectionDetails("MTNGH", "12345", null, null, TransactionId: "test-transaction"),
            CancellationToken.None);

        Assert.False(result.Success);
        Assert.Contains("valid Ghana mobile number", result.Error, StringComparison.OrdinalIgnoreCase);
        Assert.False(submittedCollection);

        HttpResponseMessage MarkCollectionSubmitted()
        {
            submittedCollection = true;
            return JsonResponse("""{"transactionStatus":"PENDING"}""");
        }
    }

    [Fact]
    public async Task CollectionRejectsBankPartnerWithoutSubmittingTransaction()
    {
        var submittedCollection = false;
        var gateway = CreateGateway(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/transactions/collection" => MarkCollectionSubmitted(),
            _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
        });

        var result = await gateway.CreatePaymentIntentAsync(
            10m, "GHS", Guid.NewGuid(), Guid.NewGuid(),
            new EganowCollectionDetails("GCBGH", "1234567890", "Test User", null, TransactionId: "test-transaction"),
            CancellationToken.None);

        Assert.False(result.Success);
        Assert.Contains("card or mobile-money", result.Error, StringComparison.OrdinalIgnoreCase);
        Assert.False(submittedCollection);

        HttpResponseMessage MarkCollectionSubmitted()
        {
            submittedCollection = true;
            return JsonResponse("""{"transactionStatus":"PENDING"}""");
        }
    }

    [Fact]
    public async Task CollectionRequiresApplicationGeneratedTransactionId()
    {
        var gateway = CreateGateway(_ => throw new InvalidOperationException("No provider request should be sent."));

        var result = await gateway.CreatePaymentIntentAsync(
            10m, "GHS", Guid.NewGuid(), Guid.NewGuid(),
            new EganowCollectionDetails("MTNGH", "0240000000", "Test User", null),
            CancellationToken.None);

        Assert.False(result.Success);
        Assert.Contains("transaction ID is required", result.Error, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public async Task TokenTimeoutDoesNotReportCollectionAsPending()
    {
        var collectionSubmitted = false;
        var gateway = CreateGateway(request =>
        {
            if (request.RequestUri!.AbsolutePath == "/api/auth/token")
                throw new TaskCanceledException("Provider token request timed out.");
            if (request.RequestUri.AbsolutePath == "/api/transactions/collection")
                collectionSubmitted = true;
            throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}");
        });

        var result = await gateway.CreatePaymentIntentAsync(
            10m, "GHS", Guid.NewGuid(), Guid.NewGuid(),
            new EganowCollectionDetails("MTNGH", "0240000000", "Test User", null, TransactionId: "test-transaction"),
            CancellationToken.None);

        Assert.False(result.Success);
        Assert.Contains("timed out before submission", result.Error, StringComparison.OrdinalIgnoreCase);
        Assert.True(result.UpstreamFailure);
        Assert.False(collectionSubmitted);
    }

    [Fact]
    public async Task TokenAuthenticationRejectionIsNotReportedAsAnUpstreamOutage()
    {
        var paths = new List<string>();
        var gateway = CreateGateway(request =>
        {
            paths.Add(request.RequestUri!.AbsolutePath);
            return new HttpResponseMessage(HttpStatusCode.Unauthorized);
        });

        var result = await gateway.CreatePaymentIntentAsync(
            10m, "GHS", Guid.NewGuid(), Guid.NewGuid(),
            new EganowCollectionDetails("MTNGH", "0240000000", "Test User", null, TransactionId: "test-transaction"),
            CancellationToken.None);

        Assert.False(result.Success);
        Assert.False(result.UpstreamFailure);
        Assert.Contains("401", result.Error);
        Assert.Equal(new[] { "/api/auth/token" }, paths);
    }

    [Fact]
    public async Task HttpRequestsAndResponsesAreLoggedWithoutSensitiveValues()
    {
        var logMessages = new List<string>();
        var logger = new CapturingLogger<EganowPaymentGateway>(logMessages);
        var gateway = CreateGateway(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/auth/token" => JsonResponse("""{"developerJwtToken":"provider-token-secret"}"""),
            "/api/vas/kyc" => JsonResponse("""{"isSuccess":true,"accountName":"Ama Mensah"}"""),
            "/api/transactions/collection" => new HttpResponseMessage(HttpStatusCode.Forbidden)
            {
                Content = new StringContent(
                    """{"isSuccess":false,"message":"Service is not enabled","accountNoOrCardNoOrMSISDN":"233200664631"}""",
                    Encoding.UTF8,
                    "application/json")
            },
            _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
        }, logger: logger);

        var result = await gateway.CreatePaymentIntentAsync(
            10m, "GHS", Guid.NewGuid(), Guid.NewGuid(),
            new EganowCollectionDetails(
                "MTNGH", "0200664631", "Ama Mensah", null, TransactionId: "private-transaction-id"),
            CancellationToken.None);

        Assert.False(result.Success);
        Assert.Contains(logMessages, message => message.Contains("Eganow HTTP request", StringComparison.Ordinal)
            && message.Contains("/api/transactions/collection", StringComparison.Ordinal));
        Assert.Contains(logMessages, message => message.Contains("Eganow HTTP response", StringComparison.Ordinal)
            && message.Contains("status=403", StringComparison.Ordinal)
            && message.Contains("Service is not enabled", StringComparison.Ordinal));
        var allLogs = string.Join(Environment.NewLine, logMessages);
        Assert.DoesNotContain("collection-user", allLogs);
        Assert.DoesNotContain("collection-password", allLogs);
        Assert.DoesNotContain("collection-secret", allLogs);
        Assert.DoesNotContain("provider-token-secret", allLogs);
        Assert.DoesNotContain("Ama Mensah", allLogs);
        Assert.DoesNotContain("233200664631", allLogs);
        Assert.DoesNotContain("private-transaction-id", allLogs);
    }

    [Fact]
    public async Task PartnerListsUseDocumentedGhanaCodesWithoutProviderRequests()
    {
        IPaymentGateway gateway = CreateGateway(
            _ => throw new InvalidOperationException("Partner listing should not call the provider."));

        var collectionPartners = await gateway.GetPartnersAsync("GH0233", false, CancellationToken.None);
        Assert.Contains(collectionPartners, item => item.Code == "CARDGATEWAY" && item.AccountType == "card");
        Assert.Contains(collectionPartners, item => item.Code == "MTNGH" && item.AccountType == "momo");
        Assert.DoesNotContain(collectionPartners, item => item.AccountType == "bank");

        var payoutPartners = await gateway.GetPartnersAsync("GH0233", true, CancellationToken.None);
        Assert.Contains(payoutPartners, item => item.Code == "GCBGH" && item.AccountType == "bank");
        Assert.Contains(payoutPartners, item => item.Code == "TCELGH" && item.AccountType == "momo");
        Assert.DoesNotContain(payoutPartners, item => item.AccountType == "card");
        Assert.Empty(await gateway.GetPartnersAsync("US0001", true, CancellationToken.None));
    }

    [Fact]
    public async Task SubscriptionCollectionPerformsKycAndUsesResolvedAccountName()
    {
        var requests = new List<(string Path, string Body, string? Authorization, string? XAuth)>();
        var gateway = CreateGateway(request =>
        {
            var body = request.Content?.ReadAsStringAsync().GetAwaiter().GetResult() ?? string.Empty;
            requests.Add((request.RequestUri!.AbsolutePath, body,
                request.Headers.Authorization?.ToString(),
                request.Headers.TryGetValues("x-Auth", out var values) ? values.Single() : null));
            return request.RequestUri.AbsolutePath switch
            {
                "/api/auth/token" => JsonResponse("""{"developerJwtToken":"test-token","isSuccess":true}"""),
                "/api/vas/kyc" => JsonResponse("""{"isSuccess":true,"accountName":"Ama Mensah"}"""),
                "/api/transactions/collection" => JsonResponse("""{"transactionStatus":"PENDING","transactionId":"provider-transaction"}"""),
                _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
            };
        });

        var result = await gateway.CreatePaymentIntentAsync(
            1m, "GHS", Guid.NewGuid(), Guid.NewGuid(),
            new EganowCollectionDetails(
                "TCELGH", "0200664631", null, "Subscription test",
                TransactionId: "test-transaction"),
            CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal("pending", result.Status);
        var tokenRequest = Assert.Single(requests, request => request.Path == "/api/auth/token");
        Assert.StartsWith("Basic ", tokenRequest.Authorization);
        Assert.Null(tokenRequest.XAuth);
        var kycRequest = Assert.Single(requests, request => request.Path == "/api/vas/kyc");
        Assert.Equal("Bearer test-token", kycRequest.Authorization);
        Assert.Equal("collection-secret", kycRequest.XAuth);
        using (var kycBody = JsonDocument.Parse(kycRequest.Body))
        {
            Assert.Equal("TCELGH", kycBody.RootElement.GetProperty("paypartnerCode").GetString());
            Assert.Equal("233200664631", kycBody.RootElement.GetProperty("accountNoOrCardNoOrMSISDN").GetString());
            Assert.Equal("GH0233", kycBody.RootElement.GetProperty("countryCode").GetString());
        }
        var collectionRequest = Assert.Single(requests, request => request.Path == "/api/transactions/collection");
        Assert.Equal("Bearer test-token", collectionRequest.Authorization);
        Assert.Equal("collection-secret", collectionRequest.XAuth);
        using var collectionBody = JsonDocument.Parse(collectionRequest.Body);
        Assert.Equal("Ama Mensah", collectionBody.RootElement.GetProperty("accountName").GetString());
        Assert.Equal("https://callback.example.test/eganow", collectionBody.RootElement.GetProperty("callback").GetString());
    }

    [Fact]
    public async Task SubscriptionCollectionContinuesWhenKycFails()
    {
        var collectionSubmitted = false;
        string? submittedBody = null;
        var paths = new List<string>();
        var gateway = CreateGateway(request =>
        {
            var path = request.RequestUri!.AbsolutePath;
            paths.Add(path);
            return path switch
            {
                "/api/auth/token" => JsonResponse("""{"developerJwtToken":"test-token"}"""),
                "/api/vas/kyc" => new HttpResponseMessage(HttpStatusCode.Forbidden)
                {
                    Content = new StringContent(
                        """{"message":"KYC is not available for this operator."}""",
                        Encoding.UTF8,
                        "application/json")
                },
                "/api/transactions/collection" => MarkCollectionSubmitted(request),
                _ => throw new InvalidOperationException($"Unexpected request path: {path}")
            };
        });

        var result = await gateway.CreatePaymentIntentAsync(
            1m, "GHS", Guid.NewGuid(), Guid.NewGuid(),
            new EganowCollectionDetails(
                "TCELGH", "0200664631", "Original Name", "Subscription test",
                TransactionId: "test-transaction"),
            CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal("pending", result.Status);
        Assert.True(collectionSubmitted);
        Assert.Equal(
            new[] { "/api/auth/token", "/api/vas/kyc", "/api/transactions/collection" },
            paths);
        using var submittedCollection = JsonDocument.Parse(submittedBody!);
        Assert.Equal("Original Name", submittedCollection.RootElement.GetProperty("accountName").GetString());

        HttpResponseMessage MarkCollectionSubmitted(HttpRequestMessage request)
        {
            collectionSubmitted = true;
            submittedBody = request.Content!.ReadAsStringAsync().GetAwaiter().GetResult();
            return JsonResponse("""{"transactionStatus":"PENDING"}""");
        }
    }

    [Fact]
    public async Task PayoutRejectsCardPartnerBeforeSubmittingTransaction()
    {
        var submittedPayout = false;
        var gateway = CreateGateway(request =>
        {
            if (request.RequestUri!.AbsolutePath == "/api/auth/token")
                return JsonResponse("""{"developerJwtToken":"test-token"}""");
            return request.RequestUri.AbsolutePath switch
            {
                "/api/transactions/payout" => MarkPayoutSubmitted(),
                _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
            };
        });

        var result = await gateway.InitiatePayoutAsync(new EganowPayoutRequest(
            "transaction-1", "CARDGATEWAY", "4111111111111111", "Test User",
            20m, "GHS", null, "https://callback.example.test/eganow"), CancellationToken.None);

        Assert.False(result.Success);
        Assert.Equal("failed", result.Status);
        Assert.Contains("bank or mobile-money", result.Error, StringComparison.OrdinalIgnoreCase);
        Assert.False(submittedPayout);

        HttpResponseMessage MarkPayoutSubmitted()
        {
            submittedPayout = true;
            return JsonResponse("""{"transactionStatus":"PENDING"}""");
        }
    }

    [Fact]
    public async Task PayoutWithAcceptedResponseAndNoStatusRemainsPendingForReconciliation()
    {
        var payoutSubmitted = false;
        var requestPaths = new List<string>();
        string? payoutBody = null;
        var gateway = CreateGateway(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/auth/token" => RecordRequest("/api/auth/token", JsonResponse("""{"developerJwtToken":"test-token"}""")),
            "/api/vas/kyc" => RecordRequest("/api/vas/kyc", JsonResponse("""{"isSuccess":true,"accountName":"Test User"}""")),
            "/api/transactions/payout" => MarkPayoutSubmitted(request),
            _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
        });

        var result = await gateway.InitiatePayoutAsync(new EganowPayoutRequest(
            "transaction-accepted", "MTNGH", "0200664631", "Test User",
            1m, "GHS", null, "https://callback.example.test/eganow"), CancellationToken.None);

        Assert.True(payoutSubmitted);
        Assert.True(result.Success);
        Assert.Equal("pending", result.Status);
        Assert.Null(result.Error);
        Assert.True(requestPaths.IndexOf("/api/vas/kyc") < requestPaths.IndexOf("/api/transactions/payout"));
        using var submittedBody = JsonDocument.Parse(payoutBody!);
        Assert.Equal("233200664631", submittedBody.RootElement.GetProperty("accountNoOrCardNoOrMSISDN").GetString());
        Assert.Equal("Test User", submittedBody.RootElement.GetProperty("accountName").GetString());

        HttpResponseMessage RecordRequest(string path, HttpResponseMessage response)
        {
            requestPaths.Add(path);
            return response;
        }

        HttpResponseMessage MarkPayoutSubmitted(HttpRequestMessage request)
        {
            payoutSubmitted = true;
            requestPaths.Add("/api/transactions/payout");
            payoutBody = request.Content!.ReadAsStringAsync().GetAwaiter().GetResult();
            return JsonResponse("""{"Status":false,"Message":"Successfully Accepted Request","TransactionId":null}""");
        }
    }

    [Fact]
    public async Task PayoutContinuesWhenMobileMoneyKycFails()
    {
        var payoutSubmitted = false;
        string? submittedBody = null;
        var gateway = CreateGateway(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/auth/token" => JsonResponse("""{"developerJwtToken":"test-token"}"""),
            "/api/vas/kyc" => JsonResponse("""{"isSuccess":false,"message":"Number not found"}"""),
            "/api/transactions/payout" => MarkPayoutSubmitted(request),
            _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
        });

        var result = await gateway.InitiatePayoutAsync(new EganowPayoutRequest(
            "transaction-kyc-failed", "MTNGH", "0200664631", "Test User",
            1m, "GHS", null, "https://callback.example.test/eganow"), CancellationToken.None);

        Assert.True(result.Success);
        Assert.Equal("pending", result.Status);
        Assert.True(payoutSubmitted);
        using var submittedPayout = JsonDocument.Parse(submittedBody!);
        Assert.Equal("Test User", submittedPayout.RootElement.GetProperty("accountName").GetString());

        HttpResponseMessage MarkPayoutSubmitted(HttpRequestMessage request)
        {
            payoutSubmitted = true;
            submittedBody = request.Content!.ReadAsStringAsync().GetAwaiter().GetResult();
            return JsonResponse("""{"transactionStatus":"PENDING"}""");
        }
    }

    [Fact]
    public async Task StatusAndInternalTransferUseDocumentedTransactionRoutes()
    {
        string? transferBody = null;
        var gateway = CreateGateway(request =>
        {
            if (request.RequestUri!.AbsolutePath == "/api/transactions/collection-to-payout")
                transferBody = request.Content!.ReadAsStringAsync().GetAwaiter().GetResult();
            return request.RequestUri.AbsolutePath switch
            {
                "/api/auth/token" => JsonResponse("""{"developerJwtToken":"test-token"}"""),
                "/api/transactions/status" => JsonResponse("""{"TransactionStatus":"SUCCESSFUL"}"""),
                "/api/transactions/collection-to-payout" => JsonResponse("""{"isSuccess":true,"eganowReferenceNo":"transfer-ref"}"""),
                _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
            };
        });

        var status = await gateway.CheckTransactionStatusAsync("transaction-2", CancellationToken.None);
        var transfer = await gateway.InternalTransferAsync(15m, "collection", "payout", CancellationToken.None);

        Assert.Equal(PaymentCheckStatus.Succeeded, status?.Status);
        Assert.True(transfer.Success);
        Assert.Equal("transfer-ref", transfer.ProviderReference);
        using var requestBody = JsonDocument.Parse(transferBody!);
        Assert.Equal(15m, requestBody.RootElement.GetProperty("transactionAmount").GetDecimal());
        Assert.Equal("GH0233", requestBody.RootElement.GetProperty("countryCode").GetString());
    }

    [Fact]
    public void WebhookParserAcceptsEganowPascalCaseSuccessCallback()
    {
        var gateway = CreateGateway(_ => throw new InvalidOperationException("No provider request should be sent."));

        var result = gateway.VerifyAndParseWebhook(
            """{"TransactionId":"BOF20261127111905TESTPACKAGEINITIALCOL403","EganowReferenceNo":"GHJEG84AEB679C6D449E0921A93C9FEF26AEC","TransactionStatus":"SUCCESSFUL","PayPartnerTransactionId":"0000015460983551","FailureReason":""}""",
            "collection-secret");

        Assert.NotNull(result);
        Assert.Equal("BOF20261127111905TESTPACKAGEINITIALCOL403", result.ProviderPaymentIntentId);
        Assert.Equal(WebhookEventType.PaymentSucceeded, result.Type);
    }

    [Fact]
    public void WebhookParserAcceptsConfiguredPayoutCredential()
    {
        var gateway = CreateGateway(
            _ => throw new InvalidOperationException("No provider request should be sent."),
            payoutXAuth: "payout-secret");

        var result = gateway.VerifyAndParseWebhook(
            """{"transactionId":"payout-transaction","transactionStatus":"SUCCESSFUL"}""",
            "payout-secret");

        Assert.NotNull(result);
        Assert.Equal("payout-transaction", result.ProviderPaymentIntentId);
        Assert.Equal(WebhookEventType.PaymentSucceeded, result.Type);
    }

    [Fact]
    public async Task StatusTimeoutLeavesTransactionUnresolvedWithoutThrowing()
    {
        var gateway = CreateGateway(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/auth/token" => JsonResponse("""{"developerJwtToken":"test-token"}"""),
            "/api/transactions/status" => throw new TaskCanceledException("Provider status request timed out."),
            _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
        });

        var status = await gateway.CheckTransactionStatusAsync("transaction-3", CancellationToken.None);

        Assert.Null(status);
    }

    [Fact]
    public async Task InternalTransferReportsProviderLevelFailure()
    {
        var gateway = CreateGateway(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/auth/token" => JsonResponse("""{"developerJwtToken":"test-token"}"""),
            "/api/transactions/collection-to-payout" => JsonResponse("""{"isSuccess":false,"message":"Insufficient collection balance"}"""),
            _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
        });

        var result = await gateway.InternalTransferAsync(15m, "collection", "payout", CancellationToken.None);

        Assert.False(result.Success);
        Assert.Contains("Insufficient collection balance", result.Error);
    }

    [Fact]
    public async Task BalanceParsingKeepsAvailableSeparateAndNullWhenNotProvided()
    {
        var responseBody = """{"collection":{"currentBalance":120.5,"availableBalance":80.25},"payout":{"currentBalance":45.75}}""";
        var gateway = CreateGateway(request => request.RequestUri!.AbsolutePath switch
        {
            "/api/auth/token" => JsonResponse("""{"developerJwtToken":"test-token"}"""),
            "/api/transactions/get-balances" => JsonResponse(responseBody),
            _ => throw new InvalidOperationException($"Unexpected request path: {request.RequestUri.AbsolutePath}")
        });

        var balances = await gateway.GetAccountBalancesAsync(CancellationToken.None);

        Assert.NotNull(balances);
        Assert.Equal(120.5m, balances.CollectionBalance);
        Assert.Equal(80.25m, balances.CollectionAvailableBalance);
        Assert.Equal(45.75m, balances.PayoutBalance);
        Assert.Null(balances.PayoutAvailableBalance);
    }

    private static EganowPaymentGateway CreateGateway(
        Func<HttpRequestMessage, HttpResponseMessage> responder,
        string? payoutXAuth = null,
        ILogger<EganowPaymentGateway>? logger = null)
    {
        var config = new PluggableGatewayConfig(
            Guid.NewGuid(),
            "collection-user",
            "collection-password",
            "collection-secret",
            "https://callback.example.test/eganow",
            "https://api.example.test",
            PayoutXAuth: payoutXAuth);
        return new EganowPaymentGateway(config, new HttpClient(new StubHttpMessageHandler(responder)), logger);
    }

    private static HttpResponseMessage JsonResponse(string json) => new(HttpStatusCode.OK)
    {
        Content = new StringContent(json, Encoding.UTF8, "application/json")
    };

    private sealed class StubHttpMessageHandler(Func<HttpRequestMessage, HttpResponseMessage> responder)
        : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(responder(request));
    }

    private sealed class CapturingLogger<T>(List<string> messages) : ILogger<T>
    {
        public IDisposable? BeginScope<TState>(TState state) where TState : notnull => null;

        public bool IsEnabled(LogLevel logLevel) => true;

        public void Log<TState>(
            LogLevel logLevel,
            EventId eventId,
            TState state,
            Exception? exception,
            Func<TState, Exception?, string> formatter) =>
            messages.Add(formatter(state, exception));
    }
}
