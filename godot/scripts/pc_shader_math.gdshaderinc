// Signed distances occur on both sides of a highlight. GLSL ES pow(x, 2)
// is undefined for negative x, even when the exponent is an integer.
float pc_gaussian(float x) {
    return exp(-x*x);
}

// Explicit axis values also give the centre of radial effects a stable phase.
float pc_atan2(float y, float x) {
    if (x == 0.0) return sign(y)*1.5707963267948966;
    return atan(y,x);
}
