using BuildMate.Domain.Entities;

namespace BuildMate.Services.Catalog;

public static class FamilyAxes
{
    /// <param name="narrow">
    /// Family shared by several brands: each option row only offers what exists with the options above it —
    /// every Brand, then the Classes of the selected brand, then only the Sizes of that brand + class (then Lengths…).
    /// So picking a size never jumps to another brand.
    /// </param>
    /// <param name="classLabel">Shown name of the Class row ("Color" for Electrical › Cable).</param>
    public static List<VariantAxisDto> Build(Product current, List<Product> products, bool narrow = false, string classLabel = "Class")
    {
        Dictionary<string, string> Options(Product p)
        {
            var values = Variants.Parse(p.VariantLabel).GroupBy(x => x.Name).ToDictionary(g => g.Key, g => g.First().Value);
            values["Brand"] = p.Brand.Name;
            var cls = p.ProductClass ?? PipeOptions.Spec(p, "Class");
            if (string.IsNullOrWhiteSpace(cls)) cls = PipeOptions.Spec(p, "SDR");
            if (string.IsNullOrWhiteSpace(cls)) cls = PipeOptions.Spec(p, "Schedule");
            if (!string.IsNullOrWhiteSpace(cls)) values["Class"] = cls;
            var size = p.Size ?? PipeOptions.Spec(p, "Size");
            if (string.IsNullOrEmpty(size) && !string.IsNullOrEmpty(p.VariantLabel) && !p.VariantLabel.Contains(':')) size = p.VariantLabel;
            if (!string.IsNullOrWhiteSpace(size)) values["Size"] = size;
            if (!string.IsNullOrWhiteSpace(p.Length)) values["Length"] = p.Length;
            // Product attributes (Module / Color / Series / Current rating) — only when set; a "Colour" option written in
            // the variant label wins over the Color field.
            foreach (var (name, value) in ProductAttributes.Specs(p))
                if (!values.ContainsKey(name) && !(name == "Color" && values.ContainsKey("Colour"))) values[name] = value;
            return values;
        }
        var mine = Options(current);
        var rows = products.Select(p => (Product: p, Values: Options(p))).ToList();
        // Put category-specific attributes first so the shop can show its preferred option rows first.
        // Keep populated attributes even when every family member currently has the same value (for example,
        // a family that is currently all White).
        var preferredNames = new[] { "Brand", "Module", "Color", "Series", "Current Rating", "Trap Type", "Trap Size", "Class", "Size", "Length" };
        var availableNames = rows.SelectMany(r => r.Values.Keys).Distinct().Where(n => rows.Any(r => r.Values.ContainsKey(n))).ToList();
        var names = preferredNames.Where(availableNames.Contains)
            .Concat(availableNames.Where(n => !preferredNames.Contains(n))).ToList();
        // Rows that agree with the current product on every option above this one (narrow mode only).
        List<(Product Product, Dictionary<string, string> Values)> Pool(string axis) => !narrow ? rows : rows.Where(r =>
            names.TakeWhile(n => n != axis).Where(mine.ContainsKey).All(n => r.Values.GetValueOrDefault(n) == mine[n])).ToList();
        return names.Select(axis => (axis, pool: Pool(axis))).Select(a => new VariantAxisDto(a.axis == "Class" ? classLabel : a.axis,
            a.pool.Where(r => r.Values.ContainsKey(a.axis)).Select(r => r.Values[a.axis]).Distinct()
            .OrderBy(value => value, Comparer<string>.Create((left, right) => CompareValues(a.axis, left, right)))
            .Select(value => {
                var axis = a.axis;
                var best = a.pool.Where(r => r.Values.GetValueOrDefault(axis) == value)
                    .OrderByDescending(r => names.Where(n => n != axis && mine.ContainsKey(n) && mine[n] == r.Values.GetValueOrDefault(n))
                        // Narrow: keep the higher rows first (a brand switch keeps the class before the size).
                        .Sum(n => narrow ? Math.Pow(2, names.Count - names.IndexOf(n)) : 1))
                    .ThenByDescending(r => r.Product.AvailableQty > 0).ThenBy(r => r.Product.Sequence).ThenBy(r => r.Product.Id).First();
                return new VariantChoiceDto(value, best.Product.Id, mine.GetValueOrDefault(axis) == value,
                    names.Where(n => n != axis && mine.ContainsKey(n)).All(n => mine[n] == best.Values.GetValueOrDefault(n)), best.Product.AvailableQty > 0);
            }).ToList())).Where(a => a.Choices.Count > 0).ToList();
    }

    private static decimal SortValue(string axis, string value)
    {
        if (axis is not ("Size" or "Length")) return decimal.MaxValue;
        // Supplier size labels often append an inch equivalent, for example "110 MM (4\")".
        // Parse the leading measurement so the display annotation does not disable size ordering.
        var measurable = value;
        if (axis == "Size")
        {
            var leadingMeasure = LeadingMeasure.Match(value);
            if (leadingMeasure.Success) measurable = leadingMeasure.Value;
        }
        try { return CatalogMeasure.Parse(measurable)?.NormalizedValue ?? decimal.MaxValue; }
        catch (Common.AppException) { return decimal.MaxValue; } // Legacy labels remain displayable.
    }

    private static int CompareValues(string axis, string left, string right)
    {
        if (axis == "Size")
        {
            // Compare the first numeric dimension for every size, then the second dimension
            // when present. This also keeps mixed labels such as "20 MM" and "20x15" numeric.
            var leftKey = SizeSortKey(left);
            var rightKey = SizeSortKey(right);
            var first = leftKey.First.CompareTo(rightKey.First);
            if (first != 0) return first;
            var second = leftKey.Second.CompareTo(rightKey.Second);
            if (second != 0) return second;
        }
        else if (axis == "Length")
        {
            var numeric = SortValue(axis, left).CompareTo(SortValue(axis, right));
            if (numeric != 0) return numeric;
        }

        return Comparer<string>.Default.Compare(left, right);
    }

    private static (decimal First, decimal Second) SizeSortKey(string value)
    {
        var compound = CompoundSize.Match(value);
        if (compound.Success &&
            decimal.TryParse(compound.Groups[1].Value, System.Globalization.NumberStyles.Number,
                System.Globalization.CultureInfo.InvariantCulture, out var first) &&
            decimal.TryParse(compound.Groups[2].Value, System.Globalization.NumberStyles.Number,
                System.Globalization.CultureInfo.InvariantCulture, out var second))
            return (first, second);

        return (SortValue("Size", value), 0m);
    }

    private static readonly System.Text.RegularExpressions.Regex CompoundSize = new(
        @"^\s*(\d+(?:\.\d+)?)\s*[x×]\s*(\d+(?:\.\d+)?)",
        System.Text.RegularExpressions.RegexOptions.IgnoreCase | System.Text.RegularExpressions.RegexOptions.CultureInvariant);

    private static readonly System.Text.RegularExpressions.Regex LeadingMeasure = new(
        @"^\s*[+-]?(?:\d+(?:\.\d+)?|\.\d+)\s*[a-zA-Z².]+",
        System.Text.RegularExpressions.RegexOptions.IgnoreCase | System.Text.RegularExpressions.RegexOptions.CultureInvariant);
}
