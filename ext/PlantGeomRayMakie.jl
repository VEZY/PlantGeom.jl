module PlantGeomRayMakie

import PlantGeom
import Makie
import RayMakie
import Hikari
import Hikari.TextureNodes as TN
import Hikari.TextureNodes: image_texture, normal_map

active() = Makie.current_backend() === RayMakie

function shader(mat::PlantGeom.BotanicalMaterial, maps, back=nothing)
    # Only albedo is sRGB. Decoding the other maps would bias normals and gloss.
    pigment = image_texture(RayMakie.to_spectrum(maps.albedo))
    encoded = image_texture(maps.normal)
    rough = image_texture(maps.roughness).y
    transmission = pigment
    if !isnothing(back)
        # Reflection preserves the view vector's signed component along
        # the shading normal. This also handles secondary rays, without
        # duplicating triangles or choosing a side on the CPU.
        facing = TN.vector_math(:dot, TN.normal(), TN.texture_coordinate().reflection)
        underside = TN.less(facing, 0f0)
        other = image_texture(RayMakie.to_spectrum(back.albedo))
        transmission = TN.mix(pigment, other, 0.5f0)
        pigment = TN.mix(pigment, other, underside)
        rough = TN.mix(rough, image_texture(back.roughness).y, underside)
        # Hikari flips the whole perturbed normal for a back hit. Keep the
        # tangent axes in the original UV directions by undoing that flip.
        other_normal = image_texture(back.normal) * (-1f0, -1f0, 1f0) + (1f0, 1f0, 0f0)
        encoded = TN.mix(encoded, other_normal, underside)
    end
    normal = normal_map(encoded)
    surface = Hikari.Principled(;
        base_color=pigment, normal, roughness=rough,
        specular_ior_level=0.28f0, coat_weight=mat.coat, coat_roughness=0.25f0,
    )
    iszero(mat.translucency) && return surface
    transmitted = Hikari.Translucent(; color=transmission * (2.3f0, 1.75f0, 0.95f0), normal)
    return Hikari.Mix(surface, transmitted; factor=mat.translucency)
end

end
