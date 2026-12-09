using System.Text.RegularExpressions;
using HospitalitySaaS.Application.Finance;
using HospitalitySaaS.Domain.Entities;
using Xunit;

namespace HospitalitySaaS.Tests;

public sealed class AccountingSourceTypeContractTests
{
    [Fact]
    public void LiteralJournalSourceTypesHaveResolvers()
    {
        var sourceRoot = FindSourceRoot();
        var discoveredTypes = Directory.EnumerateFiles(sourceRoot, "*.cs", SearchOption.AllDirectories)
            .SelectMany(ReadJournalSourceTypes)
            .Distinct(StringComparer.Ordinal)
            .OrderBy(item => item, StringComparer.Ordinal)
            .ToArray();

        var unsupportedTypes = discoveredTypes
            .Where(item => !AccountingSourceExistenceService.SupportsSourceType(item))
            .ToArray();

        Assert.True(
            unsupportedTypes.Length == 0,
            $"Journal source types without a resolver: {string.Join(", ", unsupportedTypes)}");
    }

    [Fact]
    public void DynamicJournalSourceTypesHaveResolvers()
    {
        var sourceRoot = FindSourceRoot();
        var financeServicePath = Path.Combine(
            sourceRoot, "HospitalitySaaS.Application", "Finance", "FinanceService.cs");
        var financeService = File.ReadAllText(financeServicePath);
        var allowedEganowTypes = Regex.Match(
            financeService,
            @"transactionType\s+is\s+not\s*\((?<types>[^)]*)\)",
            RegexOptions.CultureInvariant);
        Assert.True(allowedEganowTypes.Success, "Could not read the supported Eganow transaction types.");

        var dynamicSourceTypes = Enum.GetValues<GiftCardTransactionType>()
            .Select(type => $"gift_card_{type.ToString().ToLowerInvariant()}")
            .Concat(Regex.Matches(
                    allowedEganowTypes.Groups["types"].Value,
                    @"""(?<type>[a-z][a-z0-9_]*)""",
                    RegexOptions.CultureInvariant)
                .Select(match => $"eganow_{match.Groups["type"].Value}"))
            .Distinct(StringComparer.Ordinal)
            .ToArray();

        Assert.All(dynamicSourceTypes, sourceType =>
            Assert.True(AccountingSourceExistenceService.SupportsSourceType(sourceType), sourceType));
        Assert.False(AccountingSourceExistenceService.SupportsSourceType("unregistered_source"));
    }

    private static IEnumerable<string> ReadJournalSourceTypes(string path)
    {
        var source = File.ReadAllText(path);
        foreach (var type in CallArgumentLiterals(source, "new CreateJournalDraftRequest", 6))
            yield return type;
        foreach (var type in CallArgumentLiterals(source, "CreateJournalDraftAsync", 1))
            yield return type;
        foreach (var type in CallArgumentLiterals(source, "CreateOperationalJournalAsync", 1))
            yield return type;
        foreach (var type in CallArgumentLiterals(source, "PostJournalAsync", 3, minimumArgumentCount: 7))
            yield return type;

        var journalInitializer = source.IndexOf("new JournalEntry", StringComparison.Ordinal);
        while (journalInitializer >= 0)
        {
            var initializerEnd = source.IndexOf("};", journalInitializer, StringComparison.Ordinal);
            if (initializerEnd < 0)
                initializerEnd = source.Length;
            var initializer = source[journalInitializer..initializerEnd];
            foreach (Match match in Regex.Matches(
                         initializer,
                         @"\bSourceType\s*=\s*""(?<type>[a-z][a-z0-9_]*)""",
                         RegexOptions.CultureInvariant))
                yield return match.Groups["type"].Value;
            journalInitializer = source.IndexOf("new JournalEntry", initializerEnd, StringComparison.Ordinal);
        }

        foreach (Match match in Regex.Matches(
                     source,
                     @"\bsourceType\s*=\s*(?<expression>[^;\r\n]+)",
                     RegexOptions.CultureInvariant))
        {
            foreach (Match literal in Regex.Matches(
                         match.Groups["expression"].Value,
                         @"""(?<type>[a-z][a-z0-9_]*)""",
                         RegexOptions.CultureInvariant))
                yield return literal.Groups["type"].Value;
        }
    }

    private static IEnumerable<string> CallArgumentLiterals(
        string source,
        string marker,
        int argumentIndex,
        int minimumArgumentCount = 0)
    {
        var searchFrom = 0;
        while (searchFrom < source.Length)
        {
            var markerIndex = source.IndexOf(marker, searchFrom, StringComparison.Ordinal);
            if (markerIndex < 0)
                yield break;
            var openParen = source.IndexOf('(', markerIndex + marker.Length);
            if (openParen < 0)
                yield break;

            var arguments = ParseArguments(source, openParen, out var closeParen);
            searchFrom = closeParen + 1;
            if (arguments.Count < minimumArgumentCount || argumentIndex >= arguments.Count)
                continue;

            var literal = Regex.Match(
                arguments[argumentIndex],
                @"^\s*""(?<type>[a-z][a-z0-9_]*)""\s*$",
                RegexOptions.CultureInvariant);
            if (literal.Success)
                yield return literal.Groups["type"].Value;
        }
    }

    private static List<string> ParseArguments(string source, int openParen, out int closeParen)
    {
        var arguments = new List<string>();
        var argumentStart = openParen + 1;
        var parentheses = 0;
        var brackets = 0;
        var braces = 0;
        var index = argumentStart;

        while (index < source.Length)
        {
            if (source[index] == '/' && index + 1 < source.Length && source[index + 1] == '/')
            {
                index = SkipLineComment(source, index + 2);
                continue;
            }
            if (source[index] == '/' && index + 1 < source.Length && source[index + 1] == '*')
            {
                index = SkipBlockComment(source, index + 2);
                continue;
            }
            if (source[index] == '"' || source[index] == '\'')
            {
                index = SkipQuotedLiteral(source, index);
                continue;
            }

            switch (source[index])
            {
                case '(':
                    parentheses++;
                    break;
                case ')':
                    if (parentheses == 0 && brackets == 0 && braces == 0)
                    {
                        arguments.Add(source[argumentStart..index]);
                        closeParen = index;
                        return arguments;
                    }
                    parentheses--;
                    break;
                case '[':
                    brackets++;
                    break;
                case ']':
                    brackets--;
                    break;
                case '{':
                    braces++;
                    break;
                case '}':
                    braces--;
                    break;
                case ',' when parentheses == 0 && brackets == 0 && braces == 0:
                    arguments.Add(source[argumentStart..index]);
                    argumentStart = index + 1;
                    break;
            }
            index++;
        }

        closeParen = source.Length - 1;
        return arguments;
    }

    private static int SkipQuotedLiteral(string source, int quoteIndex)
    {
        var quote = source[quoteIndex];
        if (quote == '"')
        {
            var delimiterLength = 1;
            while (quoteIndex + delimiterLength < source.Length &&
                   source[quoteIndex + delimiterLength] == '"')
                delimiterLength++;
            if (delimiterLength >= 3)
            {
                var closing = new string('"', delimiterLength);
                var closingIndex = source.IndexOf(closing, quoteIndex + delimiterLength, StringComparison.Ordinal);
                return closingIndex < 0 ? source.Length : closingIndex + delimiterLength;
            }
        }

        var verbatim = quote == '"' && quoteIndex > 0 && source[quoteIndex - 1] == '@';
        var index = quoteIndex + 1;
        while (index < source.Length)
        {
            if (source[index] == quote)
            {
                if (verbatim && index + 1 < source.Length && source[index + 1] == quote)
                {
                    index += 2;
                    continue;
                }
                return index + 1;
            }
            if (!verbatim && source[index] == '\\')
                index++;
            index++;
        }
        return source.Length;
    }

    private static int SkipLineComment(string source, int index)
    {
        var lineEnd = source.IndexOf('\n', index);
        return lineEnd < 0 ? source.Length : lineEnd + 1;
    }

    private static int SkipBlockComment(string source, int index)
    {
        var commentEnd = source.IndexOf("*/", index, StringComparison.Ordinal);
        return commentEnd < 0 ? source.Length : commentEnd + 2;
    }

    private static string FindSourceRoot()
    {
        var directory = new DirectoryInfo(AppContext.BaseDirectory);
        while (directory is not null &&
               !Directory.Exists(Path.Combine(directory.FullName, "src", "HospitalitySaaS.Application")))
            directory = directory.Parent;

        Assert.NotNull(directory);
        return Path.Combine(directory!.FullName, "src");
    }
}
