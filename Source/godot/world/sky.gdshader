shader_type sky;
#include "res://world/sky_color.gdshaderinc"

void sky() {
	COLOR = dome(EYEDIR,POSITION);
}
