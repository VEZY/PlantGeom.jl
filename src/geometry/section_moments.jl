# Adapted from the VPalm section raster in PalmStudio/XPalm.jl, revision 101d03b.
# Copyright (c) 2022 CIRAD and contributors. See LICENSE-XPalm (MIT).

# Use VPalm's one-based raster and its line/focus tests, including their boundary
# cells. Changing them to analytical moments changes the calibrated stiffness.
function _beam_section(kind, width, height, grid)
    h = min(width, height) / grid
    rows = round(Int, height / h)
    cols = round(Int, width / h)
    if kind == 1 || kind == 3
        ends = kind == 1 ? [1, rows] : [rows, 1]
        left = [1 1; cols / 2 1] \ ends
        right = [cols 1; cols / 2 1] \ ends
    end
    radius = min(cols, rows) / 2
    major = max(cols, rows) / 2
    focal = sqrt(major^2 - radius^2)
    f1 = major - focal
    f2 = 2 * focal + f1
    count = 0
    sy = sx = syy = sxx = sxy = 0.0
    for row in 1:rows, col in 1:cols
        if kind == 1 || kind == 3
            a = col * left[1] + left[2]
            b = col * right[1] + right[2]
            inside = kind == 1 ? row <= min(a, b) : row >= max(a, b)
            inside || continue
        elseif kind == 4
            u, v = rows >= cols ? (row, col - cols / 2) : (col, row - rows / 2)
            sqrt((u - f1)^2 + v^2) + sqrt((u - f2)^2 + v^2) <= 2 * major || continue
        elseif kind == 5
            sqrt((row - rows / 2)^2 + (col - cols / 2)^2) <= radius || continue
        end
        count += 1
        sy += row
        sx += col
        syy += row^2
        sxx += col^2
        sxy += row * col
    end
    ix = (syy - sy^2 / count) * h^4
    iy = (sxx - sx^2 / count) * h^4
    ixy = (sxy - sx * sy / count) * h^4
    polar = ix + iy
    isfinite(polar) && ix > 0 && iy > 0 && abs(ixy) < sqrt(ix) * sqrt(iy) ||
        throw(ArgumentError("degenerate cross-section, check dimensions and section_grid"))
    return (; ix, iy, ixy, polar, area=count * h^2)
end

function _beam_inertia(section, angle)
    s, c = sincos(angle)
    return section.ix * c^2 + section.iy * s^2 + 2 * section.ixy * s * c
end
