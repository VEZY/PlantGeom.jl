# Prandtl stress function in an isosceles triangle. On the reference
# triangle 0 ≤ y ≤ 1, |x| ≤ 1-y, B = y*((1-y)^2-x^2) vanishes on all edges.
# For even i, this is the exact integral of x^i*y^j*B.
_triangle_moment(i,j) = 4.0*(i+2)*factorial(i)*factorial(j+1)/factorial(i+j+5)

function _prandtl_forms(order)
    # Rayleigh–Ritz on B*x^p*y^q, p even by symmetry. Integrating by
    # parts gives K[i,j] = -∫ (B*x^p_i*y^q_i) Δ(B*x^p_j*y^q_j).
    # All factorials fit Int64 up to order 7.
    terms = [(p,q) for p in 0:2:order for q in 0:(order-p)]
    m = _triangle_moment
    b = [2*m(p,q) for (p,q) in terms]
    xx = zeros(length(b),length(b))
    yy = similar(xx)
    for (j,(p,q)) in enumerate(terms), (i,(r,s)) in enumerate(terms)
        u,v = p+r,q+s
        xx[i,j] = (p+2)*(p+1)*m(u,v+1)
        if p >= 2
            xx[i,j] -= p*(p-1)*(m(u-2,v+1)-2*m(u-2,v+2)+m(u-2,v+3))
        end
        yy[i,j] = 2*(q+1)*(q+2)*m(u,v) - (q+2)*(q+3)*m(u,v+1)
        if q >= 1
            yy[i,j] -= q*(q+1)*(m(u,v-1)-m(u+2,v-1))
        end
    end
    return (xx,yy,b)
end

const _TRIANGLE_FORMS = _prandtl_forms(7)

function _triangle_torsion(a,h,forms=_TRIANGLE_FORMS)
    xx,yy,b = forms
    K = xx ./ a^2 .+ yy ./ h^2
    return a*h*dot(b,K \ b)
end

"""
    torsion_constant(kind, width, height)

Saint-Venant torsion constant (m⁴) for a solid homogeneous isotropic
section of full dimensions in metres. Multiply by the shear modulus G
to obtain torsional rigidity. The shapes follow [`bend_axis`](@ref).

Use 1 or 3 for an isosceles triangle (degree-seven polynomial correction
to the Prandtl bubble), 2 for a rectangle (64 odd Fourier terms), 4 for
an ellipse or 5 for a circle with diameter `min(width,height)`. Triangles
use a variational approximation, most accurate for compact sections.
This calculation permits free warping of the section. It does not account
for restrained warping, cavities or gradients in material properties.
"""
function torsion_constant(kind, width, height)
    kind isa Integer && !(kind isa Bool) && kind in 1:5 ||
        throw(ArgumentError("section must be an integer from 1 to 5"))
    w = _beam_number(width,:width)
    h = _beam_number(height,:height)
    min(w,h) > 0 || throw(ArgumentError("section dimensions must be positive"))
    t,d = minmax(w,h)
    J = if kind == 5
        π*t^4/32
    elseif kind == 4
        π*w^3*h^3/(16*(w^2+h^2))
    elseif kind == 2
        correction = sum(n -> tanh(n*π*d/(2*t))/n^5, 1:2:127)
        d*t^3/3*(1 - 192/π^5*(t/d)*correction)
    else
        _triangle_torsion(w/2,h)
    end
    isfinite(J) && J>0 || throw(ArgumentError("unrepresentable torsion constant"))
    return J
end
