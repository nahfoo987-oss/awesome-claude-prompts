#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "cJSON_Utils.h"

static int failed = 0;
#define CHECK(x) do { if (!(x)) { failed = 1; printf("line %d: %s\n", __LINE__, #x); } } while (0)
static int is(const cJSON *item, const char *json) { char *s = cJSON_PrintUnformatted(item); int same = (s != NULL) && (strcmp(s, json) == 0); if (!same) { printf("got %s\n", s ? s : "nothing"); } cJSON_free(s); return same; }

static long alive = 0;
static void *count_malloc(size_t n) { void *p = malloc(n); if (p != NULL) { alive++; } return p; }
static void count_free(void *p) { if (p != NULL) { alive--; } free(p); }

static void inside(const char *patches, int good, const char *after)
{
    long before = alive;
    cJSON *tree = cJSON_Parse("{\"first\":0,\"part\":{\"a\":1,\"list\":[1,2,3]},\"last\":9}"), *p = cJSON_Parse(patches);
    cJSON *part = cJSON_GetObjectItemCaseSensitive(tree, "part"), *last = cJSON_GetObjectItemCaseSensitive(tree, "last");
    char *was = cJSON_PrintUnformatted(p);
    int status = cJSONUtils_ApplyPatchesAtomic(part, p);
    CHECK((status == 0) == good);
    CHECK(is(tree, after));
    CHECK(is(p, was));
    CHECK(cJSON_GetObjectItemCaseSensitive(tree, "part") == part);
    CHECK(part->next == last && last->prev == part && tree->child->next == part && tree->child->prev == last);
    cJSON_free(was); cJSON_Delete(tree); cJSON_Delete(p);
    CHECK(alive == before);
}
int main(void)
{
    cJSON_Hooks hooks; hooks.malloc_fn = count_malloc; hooks.free_fn = count_free; cJSON_InitHooks(&hooks);
    inside("[{\"op\":\"add\",\"path\":\"/b\",\"value\":2},{\"op\":\"remove\",\"path\":\"/list/0\"}]", 1, "{\"first\":0,\"part\":{\"a\":1,\"list\":[2,3],\"b\":2},\"last\":9}");
    inside("[{\"op\":\"add\",\"path\":\"/b\",\"value\":2},{\"op\":\"remove\",\"path\":\"/list/0\"},{\"op\":\"remove\",\"path\":\"/gone\"}]", 0, "{\"first\":0,\"part\":{\"a\":1,\"list\":[1,2,3]},\"last\":9}");
    inside("[{\"op\":\"replace\",\"path\":\"/a\",\"value\":5},{\"op\":\"test\",\"path\":\"/a\",\"value\":1}]", 0, "{\"first\":0,\"part\":{\"a\":1,\"list\":[1,2,3]},\"last\":9}");
    /* Names differ in case only. */
    inside("[{\"op\":\"test\",\"path\":\"/A\",\"value\":1}]", 0, "{\"first\":0,\"part\":{\"a\":1,\"list\":[1,2,3]},\"last\":9}");
    inside("[]", 1, "{\"first\":0,\"part\":{\"a\":1,\"list\":[1,2,3]},\"last\":9}");
    inside("{\"op\":\"remove\",\"path\":\"/a\"}", 0, "{\"first\":0,\"part\":{\"a\":1,\"list\":[1,2,3]},\"last\":9}");
    {
        cJSON *o = cJSON_Parse("[1,2]"), *p = cJSON_Parse("[{\"op\":\"move\",\"from\":\"/0\",\"path\":\"/1\"}]");
        CHECK(cJSONUtils_ApplyPatchesAtomic(o, p) == 0 && is(o, "[2,1]"));
        CHECK(cJSONUtils_ApplyPatchesAtomic(o, NULL) != 0 && is(o, "[2,1]"));
        cJSON_Delete(o); cJSON_Delete(p); CHECK(alive == 0);
    }
    return failed;
}
