#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "cJSON_Utils.h"

static int failed = 0;
#define CHECK(x) do { if (!(x)) { failed = 1; printf("line %d: %s\n", __LINE__, #x); } } while (0)
static int is(const cJSON *item, const char *json) { char *s = cJSON_PrintUnformatted(item); int same = (s != NULL) && (strcmp(s, json) == 0); if (!same) { printf("got %s\n", s ? s : "nothing"); } cJSON_free(s); return same; }

int main(void)
{
    cJSON *o = cJSON_Parse("{\"list\":[\"a\",\"b\"]}");
    CHECK(is(cJSONUtils_GetPointer(o, "/list/1"), "\"b\""));
    CHECK(cJSONUtils_GetPointer(o, "/list/2") == NULL);
    CHECK(cJSONUtils_GetPointer(o, "/list/") == NULL);
    cJSON_Delete(o);
    return failed;
}
