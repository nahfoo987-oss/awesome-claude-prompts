#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "cJSON_Utils.h"

static int failed = 0;
#define CHECK(x) do { if (!(x)) { failed = 1; printf("line %d: %s\n", __LINE__, #x); } } while (0)
static int is(const cJSON *item, const char *json) { char *s = cJSON_PrintUnformatted(item); int same = (s != NULL) && (strcmp(s, json) == 0); if (!same) { printf("got %s\n", s ? s : "nothing"); } cJSON_free(s); return same; }
static int patch(const char *json, const char *patches, const char *after)
{
    cJSON *o = cJSON_Parse(json), *p = cJSON_Parse(patches);
    int status = cJSONUtils_ApplyPatchesCaseSensitive(o, p);
    CHECK(is(o, after));
    cJSON_Delete(o); cJSON_Delete(p);
    return status;
}

int main(void)
{
    const char *json = "{\"list\":[\"a\",\"b\"],\"\":{\"\":7},\"deep\":[[1,2]]}";
    cJSON *o = cJSON_Parse(json);
    CHECK(is(cJSONUtils_GetPointer(o, "/list/0"), "\"a\"") && is(cJSONUtils_GetPointer(o, "/list/1"), "\"b\""));
    CHECK(cJSONUtils_GetPointer(o, "/list/") == NULL && cJSONUtils_GetPointerCaseSensitive(o, "/list/") == NULL);
    CHECK(cJSONUtils_GetPointer(o, "/deep//1") == NULL && is(cJSONUtils_GetPointer(o, "/deep/0/1"), "2"));
    /* 2^64, 2^64 + 1, 2^32 for a small size_t, 10 * 2^64 and thirty nines */
    CHECK(cJSONUtils_GetPointer(o, "/list/18446744073709551616") == NULL && cJSONUtils_GetPointer(o, "/list/18446744073709551617") == NULL);
    CHECK(cJSONUtils_GetPointer(o, "/list/4294967296") == NULL && cJSONUtils_GetPointer(o, "/list/184467440737095516160") == NULL);
    CHECK(cJSONUtils_GetPointer(o, "/list/999999999999999999999999999999") == NULL && cJSONUtils_GetPointer(o, "/list/36893488147419103232") == NULL);
    CHECK(cJSONUtils_GetPointer(o, "/list/01") == NULL && cJSONUtils_GetPointer(o, "/list/1x") == NULL);
    /* An empty name is a valid key of an object. */
    CHECK(is(cJSONUtils_GetPointer(o, "/"), "{\"\":7}") && is(cJSONUtils_GetPointer(o, "//"), "7"));
    CHECK(cJSONUtils_GetPointer(o, "") == o);
    cJSON_Delete(o);

    CHECK(patch("[1,2]", "[{\"op\":\"remove\",\"path\":\"/\"}]", "[1,2]") != 0);
    CHECK(patch("[1,2]", "[{\"op\":\"remove\",\"path\":\"/18446744073709551616\"}]", "[1,2]") != 0);
    CHECK(patch("[1,2]", "[{\"op\":\"add\",\"path\":\"/\",\"value\":3}]", "[1,2]") != 0);
    CHECK(patch("[1,2]", "[{\"op\":\"add\",\"path\":\"/18446744073709551616\",\"value\":3}]", "[1,2]") != 0);
    CHECK(patch("[1,2]", "[{\"op\":\"add\",\"path\":\"/0\",\"value\":3},{\"op\":\"add\",\"path\":\"/-\",\"value\":4},{\"op\":\"remove\",\"path\":\"/1\"}]", "[3,2,4]") == 0);
    CHECK(patch("{\"a\":1}", "[{\"op\":\"add\",\"path\":\"/\",\"value\":3}]", "{\"a\":1,\"\":3}") == 0);
    return failed;
}
