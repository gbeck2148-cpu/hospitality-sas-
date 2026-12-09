using System.Security.Claims;
using HospitalitySaaS.Domain.Entities;
using HospitalitySaaS.Infrastructure.Persistence;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace HospitalitySaaS.Api.Controllers;

public sealed record CreateLegalEntityDto(string Code, string Name, string FunctionalCurrencyCode);
public sealed record CreateDepartmentDto(Guid? VenueId, string Code, string Name);
public sealed record CreateCostCentreDto(Guid? VenueId, Guid? DepartmentId, string Code, string Name);
public sealed record CreateScopedRoleAssignmentDto(
    Guid UserAccountId,
    string JobRole,
    string ScopeType,
    Guid? LegalEntityId,
    Guid? VenueId,
    Guid? DepartmentId);
public sealed record LegalEntityDto(Guid Id, string Code, string Name, string FunctionalCurrencyCode, bool IsActive);
public sealed record DepartmentDto(Guid Id, Guid? VenueId, string Code, string Name, bool IsActive);
public sealed record CostCentreDto(Guid Id, Guid? VenueId, Guid? DepartmentId, string Code, string Name, bool IsActive);
public sealed record ScopedRoleAssignmentDto(
    Guid Id,
    Guid UserAccountId,
    string JobRole,
    string ScopeType,
    Guid? LegalEntityId,
    Guid? VenueId,
    Guid? DepartmentId,
    bool IsActive);

[ApiController]
[Route("api/v1/organization")]
public sealed class OrganizationController(AppDbContext db) : ControllerBase
{
    [HttpGet("legal-entities")]
    public async Task<ActionResult<IReadOnlyList<LegalEntityDto>>> ListLegalEntities(
        [FromQuery] Guid? legalEntityId,
        CancellationToken ct)
    {
        var query = db.LegalEntities.AsNoTracking();
        if (legalEntityId is not null)
            query = query.Where(entity => entity.Id == legalEntityId);
        var entities = await query
            .OrderBy(entity => entity.Name)
            .Select(entity => new LegalEntityDto(
                entity.Id, entity.Code, entity.Name, entity.FunctionalCurrencyCode, entity.IsActive))
            .ToListAsync(ct);
        return Ok(entities);
    }

    [HttpPost("legal-entities")]
    [Authorize(Roles = "Owner")]
    public async Task<ActionResult<LegalEntityDto>> CreateLegalEntity(
        [FromBody] CreateLegalEntityDto dto,
        CancellationToken ct)
    {
        if (!ValidCodeAndName(dto.Code, dto.Name) ||
            string.IsNullOrWhiteSpace(dto.FunctionalCurrencyCode) ||
            dto.FunctionalCurrencyCode.Trim().Length != 3)
            return BadRequest(new { error = "Provide a valid entity code, name, and three-letter functional currency." });

        var currency = dto.FunctionalCurrencyCode.Trim().ToUpperInvariant();
        if (!await db.IsoCurrencies.AnyAsync(item => item.Code == currency, ct))
            return BadRequest(new { error = $"Currency '{currency}' is not configured." });

        var entity = new LegalEntity
        {
            Id = Guid.NewGuid(),
            TenantId = db.CurrentTenantId,
            Code = dto.Code.Trim().ToUpperInvariant(),
            Name = dto.Name.Trim(),
            FunctionalCurrencyCode = currency,
            CreatedAt = DateTimeOffset.UtcNow
        };
        db.LegalEntities.Add(entity);
        await db.SaveChangesAsync(ct);
        return CreatedAtAction(
            nameof(ListLegalEntities),
            new LegalEntityDto(entity.Id, entity.Code, entity.Name, entity.FunctionalCurrencyCode, entity.IsActive));
    }

    [HttpGet("departments")]
    public async Task<ActionResult<IReadOnlyList<DepartmentDto>>> ListDepartments(
        [FromQuery] Guid? venueId,
        CancellationToken ct)
    {
        var query = db.Departments.AsNoTracking();
        if (venueId is not null)
            query = query.Where(department => department.VenueId == venueId);
        var departments = await query.OrderBy(department => department.Name)
            .Select(department => new DepartmentDto(
                department.Id, department.VenueId, department.Code, department.Name, department.IsActive))
            .ToListAsync(ct);
        return Ok(departments);
    }

    [HttpPost("departments")]
    [Authorize(Roles = "Owner")]
    public async Task<ActionResult<DepartmentDto>> CreateDepartment(
        [FromBody] CreateDepartmentDto dto,
        CancellationToken ct)
    {
        if (!ValidCodeAndName(dto.Code, dto.Name))
            return BadRequest(new { error = "Department code and name are required." });
        if (dto.VenueId is Guid venueId &&
            !await db.Venues.AnyAsync(venue => venue.Id == venueId, ct))
            return BadRequest(new { error = "The venue is not part of this tenant." });

        var department = new Department
        {
            Id = Guid.NewGuid(),
            TenantId = db.CurrentTenantId,
            VenueId = dto.VenueId,
            Code = dto.Code.Trim().ToUpperInvariant(),
            Name = dto.Name.Trim(),
            CreatedAt = DateTimeOffset.UtcNow
        };
        db.Departments.Add(department);
        await db.SaveChangesAsync(ct);
        return CreatedAtAction(
            nameof(ListDepartments),
            new { venueId = department.VenueId },
            new DepartmentDto(department.Id, department.VenueId, department.Code, department.Name, department.IsActive));
    }

    [HttpGet("cost-centres")]
    public async Task<ActionResult<IReadOnlyList<CostCentreDto>>> ListCostCentres(
        [FromQuery] Guid? venueId,
        CancellationToken ct)
    {
        var query = db.CostCentres.AsNoTracking();
        if (venueId is not null)
            query = query.Where(costCentre => costCentre.VenueId == venueId);
        var costCentres = await query.OrderBy(costCentre => costCentre.Name)
            .Select(costCentre => new CostCentreDto(
                costCentre.Id, costCentre.VenueId, costCentre.DepartmentId,
                costCentre.Code, costCentre.Name, costCentre.IsActive))
            .ToListAsync(ct);
        return Ok(costCentres);
    }

    [HttpPost("cost-centres")]
    [Authorize(Roles = "Owner")]
    public async Task<ActionResult<CostCentreDto>> CreateCostCentre(
        [FromBody] CreateCostCentreDto dto,
        CancellationToken ct)
    {
        if (!ValidCodeAndName(dto.Code, dto.Name))
            return BadRequest(new { error = "Cost-centre code and name are required." });
        if (dto.DepartmentId is Guid departmentId)
        {
            var department = await db.Departments.AsNoTracking()
                .FirstOrDefaultAsync(candidate => candidate.Id == departmentId, ct);
            if (department is null ||
                dto.VenueId is not null && department.VenueId != dto.VenueId)
                return BadRequest(new { error = "The department is not part of the selected venue and tenant." });
            dto = dto with { VenueId = department.VenueId };
        }
        else if (dto.VenueId is Guid venueId &&
                 !await db.Venues.AnyAsync(venue => venue.Id == venueId, ct))
        {
            return BadRequest(new { error = "The venue is not part of this tenant." });
        }

        var costCentre = new CostCentre
        {
            Id = Guid.NewGuid(),
            TenantId = db.CurrentTenantId,
            VenueId = dto.VenueId,
            DepartmentId = dto.DepartmentId,
            Code = dto.Code.Trim().ToUpperInvariant(),
            Name = dto.Name.Trim(),
            CreatedAt = DateTimeOffset.UtcNow
        };
        db.CostCentres.Add(costCentre);
        await db.SaveChangesAsync(ct);
        return CreatedAtAction(
            nameof(ListCostCentres),
            new { venueId = costCentre.VenueId },
            new CostCentreDto(
                costCentre.Id, costCentre.VenueId, costCentre.DepartmentId,
                costCentre.Code, costCentre.Name, costCentre.IsActive));
    }

    [HttpGet("role-assignments")]
    [Authorize(Roles = "Owner")]
    public async Task<ActionResult<IReadOnlyList<ScopedRoleAssignmentDto>>> ListRoleAssignments(
        [FromQuery] Guid? userAccountId,
        CancellationToken ct)
    {
        var query = db.TenantScopedRoleAssignments.AsNoTracking();
        if (userAccountId is not null)
            query = query.Where(assignment => assignment.UserAccountId == userAccountId);
        var assignments = await query.OrderBy(assignment => assignment.UserAccountId)
            .ThenBy(assignment => assignment.JobRole)
            .Select(assignment => new ScopedRoleAssignmentDto(
                assignment.Id, assignment.UserAccountId, assignment.JobRole, assignment.ScopeType,
                assignment.LegalEntityId, assignment.VenueId, assignment.DepartmentId, assignment.IsActive))
            .ToListAsync(ct);
        return Ok(assignments);
    }

    [HttpPost("role-assignments")]
    [Authorize(Roles = "Owner")]
    public async Task<ActionResult<ScopedRoleAssignmentDto>> CreateRoleAssignment(
        [FromBody] CreateScopedRoleAssignmentDto dto,
        CancellationToken ct)
    {
        if (db.CurrentTenantId == Guid.Empty)
            return Unauthorized();
        if (string.IsNullOrWhiteSpace(dto.JobRole) ||
            dto.JobRole.Trim().Length > 100 ||
            string.IsNullOrWhiteSpace(dto.ScopeType))
            return BadRequest(new { error = "A job role and scope type are required." });

        var scopeType = dto.ScopeType.Trim();
        var shapeIsValid = scopeType switch
        {
            "Tenant" => dto.LegalEntityId is null && dto.VenueId is null && dto.DepartmentId is null,
            "LegalEntity" => dto.LegalEntityId is not null && dto.VenueId is null && dto.DepartmentId is null,
            "Venue" => dto.LegalEntityId is null && dto.VenueId is not null && dto.DepartmentId is null,
            "Department" => dto.LegalEntityId is null && dto.VenueId is null && dto.DepartmentId is not null,
            _ => false
        };
        if (!shapeIsValid)
            return BadRequest(new { error = "Scope type and scope identifier fields do not match." });

        var user = await db.UserAccounts
            .Include(account => account.JobRoleAssignments)
            .FirstOrDefaultAsync(account => account.Id == dto.UserAccountId, ct);
        if (user is null)
            return NotFound(new { error = "The user account does not belong to this tenant." });

        if (scopeType == "LegalEntity" &&
            !await db.LegalEntities.AnyAsync(entity => entity.Id == dto.LegalEntityId, ct))
            return BadRequest(new { error = "The legal entity does not belong to this tenant." });
        if (scopeType == "Venue" &&
            !await db.Venues.AnyAsync(venue => venue.Id == dto.VenueId, ct))
            return BadRequest(new { error = "The venue does not belong to this tenant." });
        if (scopeType == "Department" &&
            !await db.Departments.AnyAsync(department => department.Id == dto.DepartmentId, ct))
            return BadRequest(new { error = "The department does not belong to this tenant." });

        var roleKey = dto.JobRole.Trim();
        var isKnownRole = Enum.GetNames<TenantJobRole>().Contains(roleKey, StringComparer.Ordinal) ||
                          roleKey == "Manager" ||
                          await db.TenantCustomJobRoles.AnyAsync(role => role.RoleKey == roleKey, ct);
        if (!isKnownRole)
            return BadRequest(new { error = $"Job role '{roleKey}' is not configured for this tenant." });

        var duplicate = await db.TenantScopedRoleAssignments.AnyAsync(assignment =>
            assignment.UserAccountId == user.Id &&
            assignment.JobRole == roleKey &&
            assignment.ScopeType == scopeType &&
            assignment.LegalEntityId == dto.LegalEntityId &&
            assignment.VenueId == dto.VenueId &&
            assignment.DepartmentId == dto.DepartmentId, ct);
        if (duplicate)
            return Conflict(new { error = "This scoped role assignment already exists." });

        var actorId = Guid.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out var parsedActorId)
            ? parsedActorId
            : (Guid?)null;
        var assignment = new TenantScopedRoleAssignment
        {
            Id = Guid.NewGuid(),
            TenantId = db.CurrentTenantId,
            UserAccountId = user.Id,
            JobRole = roleKey,
            ScopeType = scopeType,
            LegalEntityId = dto.LegalEntityId,
            VenueId = dto.VenueId,
            DepartmentId = dto.DepartmentId,
            CreatedByUserId = actorId,
            CreatedAt = DateTimeOffset.UtcNow
        };
        db.TenantScopedRoleAssignments.Add(assignment);
        if (!user.JobRoleAssignments.Any(role => role.JobRole == roleKey))
        {
            user.JobRoleAssignments.Add(new UserAccountJobRole
            {
                Id = Guid.NewGuid(),
                TenantId = db.CurrentTenantId,
                UserAccountId = user.Id,
                JobRole = roleKey
            });
        }
        await db.SaveChangesAsync(ct);

        var response = ToDto(assignment);
        return CreatedAtAction(nameof(ListRoleAssignments), new { userAccountId = user.Id }, response);
    }

    [HttpDelete("role-assignments/{id:guid}")]
    [Authorize(Roles = "Owner")]
    public async Task<IActionResult> DeleteRoleAssignment(Guid id, CancellationToken ct)
    {
        var assignment = await db.TenantScopedRoleAssignments
            .FirstOrDefaultAsync(candidate => candidate.Id == id, ct);
        if (assignment is null)
            return NotFound();
        db.TenantScopedRoleAssignments.Remove(assignment);

        var hasSameRole = await db.TenantScopedRoleAssignments.AnyAsync(candidate =>
            candidate.UserAccountId == assignment.UserAccountId &&
            candidate.JobRole == assignment.JobRole &&
            candidate.Id != assignment.Id, ct);
        if (!hasSameRole)
        {
            var legacyRole = await db.Set<UserAccountJobRole>().FirstOrDefaultAsync(candidate =>
                candidate.UserAccountId == assignment.UserAccountId &&
                candidate.JobRole == assignment.JobRole, ct);
            if (legacyRole is not null)
                db.Remove(legacyRole);
        }

        await db.SaveChangesAsync(ct);
        return NoContent();
    }

    private static bool ValidCodeAndName(string? code, string? name) =>
        !string.IsNullOrWhiteSpace(code) && code.Trim().Length <= 80 &&
        !string.IsNullOrWhiteSpace(name) && name.Trim().Length <= 160;

    private static ScopedRoleAssignmentDto ToDto(TenantScopedRoleAssignment assignment) =>
        new(assignment.Id, assignment.UserAccountId, assignment.JobRole, assignment.ScopeType,
            assignment.LegalEntityId, assignment.VenueId, assignment.DepartmentId, assignment.IsActive);
}
