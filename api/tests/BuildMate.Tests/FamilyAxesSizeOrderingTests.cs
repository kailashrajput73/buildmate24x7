using BuildMate.Domain.Entities;
using BuildMate.Services.Catalog;
using Xunit;

namespace BuildMate.Tests;

public class FamilyAxesSizeOrderingTests
{
    [Fact]
    public void Compound_sizes_are_sorted_by_each_numeric_dimension()
    {
        var sizes = new[] { "100x40", "32x25", "20x15", "25x20", "25x15", "32x15" };
        var products = sizes.Select((size, index) => new Product
        {
            Id = index + 1,
            Name = size,
            Brand = new Brand { Name = "Astral" },
            Size = size,
            Sequence = index + 1,
        }).ToList();

        var axes = FamilyAxes.Build(products[0], products);

        Assert.Equal(
            new[] { "20x15", "25x15", "25x20", "32x15", "32x25", "100x40" },
            axes.Single(axis => axis.Name == "Size").Choices.Select(choice => choice.Value));
    }

    [Fact]
    public void Single_dimension_sizes_keep_numeric_measure_order()
    {
        var sizes = new[] { "110 MM (4\")", "63 MM (2\")", "100 MM (4\")", "75 MM (2½\")" };
        var products = sizes.Select((size, index) => new Product
        {
            Id = index + 1,
            Name = size,
            Brand = new Brand { Name = "Astral" },
            Size = size,
            Sequence = index + 1,
        }).ToList();

        var axes = FamilyAxes.Build(products[0], products);

        Assert.Equal(
            new[] { "63 MM (2\")", "75 MM (2½\")", "100 MM (4\")", "110 MM (4\")" },
            axes.Single(axis => axis.Name == "Size").Choices.Select(choice => choice.Value));
    }
}
