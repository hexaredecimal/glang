import std.assert;
import std.print;
import std.any;
import std.option;
import std.result;
import std.string;
import std.container.list;
import std.container.map;
import std.reflect;
import std.codec.json;

enum Role {
    Admin,
    Member,
    Guest
}

enum HttpMethod {
    Get,
    Post,
    Delete
}

[[attribute]]
struct AuthPolicy {
    bool required;
    Role min_role;
}

[[attribute]]
struct Route {
    std::string path;
    HttpMethod method;
    int version;
    double rate_limit;
    AuthPolicy policy;
}

[[attribute]]
struct Tag {
    std::string label;
}

struct Circle {
    double radius;
}

struct Rect {
    double width;
    double height;
}

struct EmptyShape {}

union Shape {
    Circle,
    Rect,
    EmptyShape
};

struct Address {
    std::string city;
    std::string country;
    int zip;
}

[[
    Route(path: "/api/users", method: HttpMethod::Post, version: 2, rate_limit: 100.5, policy: AuthPolicy{required: true, min_role: Role::Admin}),
    Tag(label: "identity"),
    Tag(label: "v2")
]]
struct User {
    int id;
    std::string name;
    std::Option<std::string> email;
    Role role;
    bool active;
    Address address;
    std::string[] tags;
    std::List<int> scores;
    int[std::string] quotas;
    (int, std::string, bool) meta;
    Shape avatar;
    Address* backup_address;
    std::string package;
}

struct FixedSample {
    int[3] nums;
    std::Result<int> status_ok;
    std::Result<int> status_err;
    std::codec::json::JsonValue raw_extra;
}

[[
    Route(path: "/health", method: HttpMethod::Get, version: 1, rate_limit: 1000.0, policy: AuthPolicy{required: false, min_role: Role::Guest}),
    Tag(label: "ops")
]]
int compute_score(int base, int bonus) {
    return base + bonus * 2;
}

[[Tag(label: "void-fn")]]
void notify_noop(std::string msg) {
}

void test_type_inspection() {
    auto int_t = std::reflect::type_of<int>();
    assert(int_t.is_valid(), "int type is valid");
    assert(int_t.kind() == std::reflect::Kind::IntKind, "int kind");
    assert(int_t.is_signed_int() && int_t.is_integer() && int_t.is_numeric() && int_t.is_primitive(), "int predicates");
    assert(int_t.size() == (4 as ulong) && int_t.align() == (4 as ulong), "int size/align");

    auto str_t = std::reflect::type_of<std::string>();
    assert(str_t.kind() == std::reflect::Kind::StringKind && str_t.is_string(), "string kind");

    auto opt_t = std::reflect::type_of<std::Option<int>>();
    assert(opt_t.is_union() && opt_t.is_option(), "Option predicates");
    assert(opt_t.union_variants().length == 2, "Option has 2 variants");

    auto res_t = std::reflect::type_of<std::Result<std::string>>();
    assert(res_t.is_union() && res_t.is_result(), "Result predicates");

    auto list_t = std::reflect::type_of<std::List<int>>();
    assert(list_t.is_struct() && list_t.is_list(), "List predicates");
    assert(unwrap_option(list_t.elem()).equals(int_t), "List elem type is int");

    auto slice_t = std::reflect::type_of<std::string[]>();
    assert(slice_t.is_slice() && unwrap_option(slice_t.elem()).equals(str_t), "slice elem");

    auto arr_t = std::reflect::type_of<int[3]>();
    assert(arr_t.is_array() && unwrap_option(arr_t.array_len()) == 3, "fixed array len");

    auto map_t = std::reflect::type_of<int[std::string]>();
    assert(map_t.is_map(), "map predicate");
    assert(unwrap_option(map_t.key_type()).equals(str_t), "map key type");
    assert(unwrap_option(map_t.value_type()).equals(int_t), "map value type");

    auto tup_t = std::reflect::type_of<(int, std::string, bool)>();
    assert(tup_t.is_tuple() && tup_t.tuple_elements().length == 3, "tuple elems");

    auto role_t = std::reflect::type_of<Role>();
    assert(role_t.is_enum(), "Role is enum");
    auto members = role_t.enum_members();
    assert(members.length == 3 && members[0].name == "Admin" && members[1].name == "Member" && members[2].name == "Guest",
           "Role enum members");

    auto user_t = std::reflect::type_of<User>();
    assert(user_t.is_struct() && user_t.num_fields() == 13, "User field count");
    auto pkg_f = unwrap_option(user_t.field_by_name("package"));
    assert(pkg_f.name == "package" && pkg_f.go_name == "glang_package", "Go keyword field metadata preserved");

    auto looked_up = unwrap_option(std::reflect::type_by_name("Address"));
    assert(looked_up.equals(std::reflect::type_of<Address>()), "type_by_name resolves struct");
    auto looked_up_ptr = unwrap_option(std::reflect::type_by_name("Address*"));
    assert(looked_up_ptr.is_pointer() && unwrap_option(looked_up_ptr.elem()).equals(looked_up), "type_by_name resolves pointer");

    auto fn_t = std::reflect::type_of(compute_score);
    assert(fn_t.is_func() && fn_t.param_types().length == 2, "func param types");
    assert(unwrap_option(fn_t.return_type()).equals(int_t), "func return type");
}

void test_value_manipulation_and_reconstruction() {
    Address addr = Address{city: "Seattle", country: "US", zip: 98101};
    auto av = std::reflect::value_from_ptr(&addr);
    assert(av.can_set(), "value_from_ptr is settable");
    assert(is_ok(av.set_field("city", std::reflect::value_of("Portland"))), "set_field city");
    assert(is_ok(av.set_field("zip", std::reflect::value_of(97201))), "set_field zip");
    assert(addr.city == "Portland" && addr.zip == 97201, "in-place pointer mutation");

    // Reconstruct struct from dynamically constructed Value map
    std::reflect::Value[std::string] fvals = [:];
    set(&fvals, "city", std::reflect::value_of("Tokyo"));
    set(&fvals, "country", std::reflect::value_of("JP"));
    set(&fvals, "zip", std::reflect::value_of(100));
    auto built_addr_v = unwrap(std::reflect::construct_struct(std::reflect::type_of<Address>(), fvals));
    Address rebuilt_addr = unwrap(std::reflect::reconstruct<Address>(built_addr_v));
    assert(rebuilt_addr.city == "Tokyo" && rebuilt_addr.country == "JP" && rebuilt_addr.zip == 100,
           "construct_struct + reconstruct<Address>");

    // Type mismatch during reconstruct returns Err
    auto bad_reconstruct = std::reflect::reconstruct<int>(built_addr_v);
    assert(is_error(bad_reconstruct), "reconstruct mismatch returns Err");

    // Map manipulation via reflect
    auto mv = unwrap(std::reflect::make_map(std::reflect::type_of<int[std::string]>()));
    assert(is_ok(mv.map_set(std::reflect::value_of("alpha"), std::reflect::value_of(10))), "map_set alpha");
    assert(is_ok(mv.map_set(std::reflect::value_of("beta"), std::reflect::value_of(20))), "map_set beta");
    assert(mv.len() == 2, "map len 2");
    assert(unwrap(unwrap_option(mv.map_get(std::reflect::value_of("beta"))).as_int()) == 20, "map_get beta");
    assert(unwrap(mv.map_delete(std::reflect::value_of("alpha"))), "map_delete alpha");
    assert(mv.len() == 1, "map len 1");

    // Slice, Array, List, Tuple construction
    auto sl_v = unwrap(std::reflect::make_slice_from(
        std::reflect::type_of<int[]>(),
        [std::reflect::value_of(1), std::reflect::value_of(2)]
    ));
    sl_v = unwrap(sl_v.append_elem(std::reflect::value_of(3)));
    int[] sl_out = unwrap(std::reflect::reconstruct<int[]>(sl_v));
    assert(sl_out.length == 3 && sl_out[2] == 3, "slice append + reconstruct");

    auto list_v = unwrap(std::reflect::make_list(
        std::reflect::type_of<std::List<std::string>>(),
        [std::reflect::value_of("x"), std::reflect::value_of("y")]
    ));
    std::List<std::string> list_out = unwrap(std::reflect::reconstruct<std::List<std::string>>(list_v));
    assert(list_out.size() == 2 && list_out.get(1) == "y", "make_list + reconstruct");

    auto tup_v = unwrap(std::reflect::make_tuple(
        std::reflect::type_of<(int, std::string)>(),
        [std::reflect::value_of(42), std::reflect::value_of("ans")]
    ));
    assert(is_ok(tup_v.tuple_set(0, std::reflect::value_of(99))), "tuple_set");
    (int, std::string) tup_out = unwrap(std::reflect::reconstruct<(int, std::string)>(tup_v));
    assert(tup_out.0 == 99 && tup_out.1 == "ans", "make_tuple + tuple_set + reconstruct");

    // Enum & Union construction
    auto role_v = unwrap(std::reflect::make_enum(std::reflect::type_of<Role>(), "Member"));
    assert(unwrap(role_v.enum_name()) == "Member" && unwrap(role_v.enum_ordinal()) == 1, "make_enum");
    assert(unwrap(std::reflect::reconstruct<Role>(role_v)) == Role::Member, "reconstruct<Role>");

    auto shape_v = unwrap(std::reflect::make_union_by_name(
        std::reflect::type_of<Shape>(),
        "Rect",
        std::reflect::value_of(Rect{width: 3.5, height: 4.5})
    ));
    assert(unwrap(shape_v.union_variant_name()) == "Rect", "union variant name");
    Shape shape_out = unwrap(std::reflect::reconstruct<Shape>(shape_v));
    double area = switch (shape_out) {
        case Rect r -> r.width * r.height
        default -> 0.0
    };
    assert(area > 15.7 && area < 15.8, "reconstruct<Shape>");

    // Dynamic function invocation
    auto res_opt = unwrap(std::reflect::call_func(compute_score, [std::reflect::value_of(10), std::reflect::value_of(5)]));
    assert(is_some(res_opt) && unwrap(unwrap_option(res_opt).as_int()) == 20, "call_func int");
    auto void_opt = unwrap(std::reflect::call_func(notify_noop, [std::reflect::value_of("hi")]));
    assert(is_none(void_opt), "call_func void returns None");
}

void test_attribute_inspection() {
    auto user_attrs = std::reflect::attributes_of<User>();
    assert(user_attrs.length == 3, "User has 3 attributes");
    assert(std::reflect::has_attribute(user_attrs, "Route"), "has Route attribute");

    auto route_raw = unwrap_option(std::reflect::find_attribute(user_attrs, "Route"));
    assert(!route_raw.is_function && route_raw.target_name == "User", "struct attribute metadata");
    assert(unwrap_option(route_raw.get_string("path")) == "/api/users", "attr get_string");
    assert(unwrap_option(route_raw.get_string("method")) == "Post", "attr enum field as string");
    assert(unwrap_option(route_raw.get_int("version")) == (2 as long), "attr get_int");

    Route route = unwrap_option(std::reflect::get_type_attribute<User, Route>());
    assert(route.path == "/api/users" && route.method == HttpMethod::Post && route.version == 2, "typed Route attr on struct");
    assert(route.rate_limit > 100.4 && route.rate_limit < 100.6, "typed float attr field");
    assert(route.policy.required == true && route.policy.min_role == Role::Admin, "nested attribute struct reconstructed");

    Tag[] tags = std::reflect::get_attributes<Tag>(user_attrs);
    assert(tags.length == 2 && tags[0].label == "identity" && tags[1].label == "v2", "multiple Tag attributes");

    auto fn_attrs = std::reflect::func_attributes(compute_score);
    assert(fn_attrs.length == 2, "compute_score has 2 attributes");
    Route fn_route = unwrap_option(std::reflect::get_func_attribute<Route>(compute_score));
    assert(fn_route.path == "/health" && fn_route.method == HttpMethod::Get && !fn_route.policy.required,
           "typed Route attr on function");

    auto by_name = std::reflect::func_attributes_by_name("notify_noop");
    assert(by_name.length == 1 && unwrap_option(std::reflect::get_attribute<Tag>(by_name)).label == "void-fn",
           "func_attributes_by_name");
    assert(std::reflect::all_attributes().length >= 6, "all_attributes populated");
}

void test_json_value_and_reflection_codec() {
    // Existing stdlib_extended JSON value tests + new Option/Result UFCS helpers
    std::string json_in = "{\"items\":[1,true,\"ok\",null],\"lang\":\"glang\"}";
    std::codec::json::JsonValue jv = unwrap(std::codec::json::parse(json_in));
    assert(unwrap_option(jv.get_string("lang")) == "glang", "JsonValue::get_string");
    assert(unwrap_option(unwrap_option(jv.at_path("items.0")).as_int()) == 1, "at_path items.0");
    assert(unwrap_option(unwrap_option(jv.at_path("items.1")).as_bool()) == true, "at_path items.1");
    assert(unwrap_option(jv.at_path("items.3")).is_null(), "at_path items.3 null");
    assert(jv.to_json_string() == json_in, "JsonValue::to_json_string");
    assert(is_error(jv.require_field("missing")), "require_field returns Err");

    // Full complex struct roundtrip using std.reflect
    std::List<int> score_list = std::List<int>::new();
    score_list.push(95);
    score_list.push(88);
    int[std::string] quotas = [:];
    set(&quotas, "api", 5000);
    set(&quotas, "storage", 250);
    Address backup = Address{city: "Austin", country: "US", zip: 78701};
    Shape avatar = Circle{radius: 12.5};

    User original = User{
        id: 7,
        name: "Ada Lovelace",
        email: some("ada@analytical.org"),
        role: Role::Admin,
        active: true,
        address: Address{city: "London", country: "UK", zip: 1001},
        tags: ["math", "compiler"],
        scores: score_list,
        quotas: quotas,
        meta: (42, "gen", true),
        avatar: avatar,
        backup_address: &backup,
        package: "architect"
    };

    std::string encoded = unwrap(std::codec::json::encode(original));
    std::string pretty = unwrap(std::codec::json::encode_pretty(original));
    assert(std::string::contains(pretty, "\n  \"name\": \"Ada Lovelace\""), "encode_pretty formatting");

    User decoded = unwrap(std::codec::json::decode<User>(encoded));
    assert(decoded.id == 7 && decoded.name == "Ada Lovelace", "decoded basic fields");
    assert(is_some(decoded.email) && unwrap_option(decoded.email) == "ada@analytical.org", "decoded Some(email)");
    assert(decoded.role == Role::Admin && decoded.active == true, "decoded enum & bool");
    assert(decoded.address.city == "London" && decoded.address.zip == 1001, "decoded nested struct");
    assert(decoded.tags.length == 2 && decoded.tags[1] == "compiler", "decoded slice");
    assert(decoded.scores.size() == 2 && decoded.scores.get(0) == 95 && decoded.scores.get(1) == 88, "decoded List");
    assert(get(decoded.quotas, "api") == 5000 && get(decoded.quotas, "storage") == 250, "decoded map");
    assert(decoded.meta.0 == 42 && decoded.meta.1 == "gen" && decoded.meta.2 == true, "decoded tuple");
    assert(decoded.backup_address != nullptr && decoded.backup_address.city == "Austin", "decoded pointer");
    assert(decoded.package == "architect", "decoded Go-keyword field");
    double av_radius = switch (decoded.avatar) {
        case Circle c -> c.radius
        default -> 0.0
    };
    assert(av_radius > 12.4 && av_radius < 12.6, "decoded tagged union");

    // Option<T> null & omitted field decoding + EmptyShape union variant + nil pointer
    std::string sparse_json = "{" +
        "\"id\":9," +
        "\"name\":\"Grace\"," +
        "\"role\":\"Member\"," +
        "\"active\":false," +
        "\"address\":{\"city\":\"NYC\",\"country\":\"US\",\"zip\":10001}," +
        "\"tags\":[]," +
        "\"scores\":[100]," +
        "\"quotas\":{}," +
        "\"meta\":[1,\"ok\",false]," +
        "\"avatar\":{\"type\":\"EmptyShape\"}," +
        "\"backup_address\":null," +
        "\"package\":\"admiral\"" +
    "}";
    User sparse = unwrap(std::codec::json::decode<User>(sparse_json));
    assert(is_none(sparse.email), "omitted Option field becomes None");
    assert(sparse.backup_address == nullptr, "null pointer decodes as nullptr");
    bool is_empty_shape = switch (sparse.avatar) {
        case EmptyShape{} -> true
        default -> false
    };
    assert(is_empty_shape, "empty union variant decoded without value field");

    // Fixed arrays, Result<T>, and embedded JsonValue roundtrip
    FixedSample fs = FixedSample{
        nums: [10, 20, 30],
        status_ok: ok(200),
        status_err: err<int>("timeout"),
        raw_extra: std::codec::json::string_val("opaque")
    };
    std::string fs_json = unwrap(std::codec::json::encode(fs));
    FixedSample fs_dec = unwrap(std::codec::json::decode<FixedSample>(fs_json));
    assert(fs_dec.nums[0] == 10 && fs_dec.nums[2] == 30, "fixed array roundtrip");
    assert(is_ok(fs_dec.status_ok) && unwrap(fs_dec.status_ok) == 200, "Result Ok roundtrip");
    assert(is_err(fs_dec.status_err) && unwrap_error(fs_dec.status_err) == "timeout", "Result Err roundtrip");
    assert(unwrap_option(fs_dec.raw_extra.as_string()) == "opaque", "embedded JsonValue roundtrip");

    // Error handling with Result<T> & Option<T>
    std::Result<Address> missing_res = std::codec::json::decode<Address>("{\"city\":\"Paris\"}");
    assert(is_error(missing_res) && std::string::contains(unwrap_error(missing_res), "missing required field 'country'"),
           "missing required field produces detailed Err");
    std::Result<Address> bad_type_res = std::codec::json::decode<Address>("{\"city\":\"Paris\",\"country\":\"FR\",\"zip\":\"bad\"}");
    assert(is_error(bad_type_res) && std::string::contains(unwrap_error(bad_type_res), "$.zip"),
           "bad field type includes JSON path in Err");

    assert(is_none(std::codec::json::decode_opt<Address>("{invalid")), "decode_opt returns None on bad JSON");
    Address fallback_addr = Address{city: "Default", country: "XX", zip: 0};
    Address used_fallback = std::codec::json::decode_or<Address>("{invalid", fallback_addr);
    assert(used_fallback.city == "Default", "decode_or returns fallback");

    // decode_field & decode_field_opt
    std::codec::json::JsonValue parsed_u = unwrap(std::codec::json::parse(encoded));
    Address inner_addr = unwrap(std::codec::json::decode_field<Address>(parsed_u, "address"));
    assert(inner_addr.city == "London", "decode_field decodes nested struct");
    assert(is_none(std::codec::json::decode_field_opt<Address>(parsed_u, "missing_key")), "decode_field_opt missing -> None");
    assert(unwrap_option(std::codec::json::decode_field_opt<Address>(parsed_u, "backup_address")).city == "Austin", "decode_field_opt present");
    std::codec::json::JsonValue parsed_sparse = unwrap(std::codec::json::parse(sparse_json));
    assert(is_none(std::codec::json::decode_field_opt<Address>(parsed_sparse, "backup_address")), "decode_field_opt null -> None");
    // Pointer construction and deref
    auto p_v = unwrap(std::reflect::new_ptr(std::reflect::type_of<int>()));
    auto p_inner = unwrap(p_v.deref());
    assert(is_ok(p_inner.set_int(1234)), "set_int through new_ptr deref");
    int* rebuilt_ptr = unwrap(std::reflect::reconstruct<int*>(p_v));
    assert(rebuilt_ptr != nullptr && *rebuilt_ptr == 1234, "reconstruct<int*>");
}

struct ExtraTypes {
    char grade;
    uchar u8;
    ushort u16;
    uint u32;
    ulong u64;
    int[int] by_id;
    std::string[Role] by_role;
    std::any dyn;
}

void test_extra_reflection_and_json_cases() {
    std::codec::json::JsonValue num_jv = std::codec::json::int_val(77);
    assert(num_jv.is_number() && unwrap(num_jv.expect_int()) == 77, "expect_int");
    assert(is_error(num_jv.expect_string()), "expect_string error");

    int[int] by_id = [:];
    set(&by_id, 10, 100);
    set(&by_id, 20, 200);
    std::string[Role] by_role = [:];
    set(&by_role, Role::Admin, "full");
    set(&by_role, Role::Guest, "read");

    std::any dyn_val = [1.5, 2.5];
    ExtraTypes ex = ExtraTypes{
        grade: 'A',
        u8: 250 as uchar,
        u16: 65000 as ushort,
        u32: 4000000000 as uint,
        u64: 9007199254740991 as ulong,
        by_id: by_id,
        by_role: by_role,
        dyn: dyn_val
    };

    std::string ex_json = unwrap(std::codec::json::encode(ex));
    ExtraTypes ex_dec = unwrap(std::codec::json::decode<ExtraTypes>(ex_json));
    assert(ex_dec.grade == 'A', "char roundtrip");
    assert(ex_dec.u8 == (250 as uchar) && ex_dec.u16 == (65000 as ushort), "uchar/ushort roundtrip");
    assert(ex_dec.u32 == (4000000000 as uint) && ex_dec.u64 == (9007199254740991 as ulong), "uint/ulong roundtrip");
    assert(get(ex_dec.by_id, 10) == 100 && get(ex_dec.by_id, 20) == 200, "int-key map roundtrip");
    assert(get(ex_dec.by_role, Role::Admin) == "full" && get(ex_dec.by_role, Role::Guest) == "read", "enum-key map roundtrip");

    // Re-encode decoded std::any and inspect
    auto re_dyn_json = unwrap(std::codec::json::to_value(ex_dec.dyn));
    assert(re_dyn_json.is_array() && unwrap_option(re_dyn_json.as_array()).length == 2, "std::any roundtrip");

    // Range & integrality error checks
    assert(is_error(std::codec::json::decode<uchar>("300")), "uchar overflow Err");
    assert(is_error(std::codec::json::decode<uint>("-5")), "negative uint Err");
    assert(is_error(std::codec::json::decode<int>("3.5")), "non-integral int Err");
    assert(is_error(std::codec::json::decode<char>("\"ab\"")), "multi-char string Err");

    // Dynamic json_to_reflect + reflect_to_json without static T at call site
    std::reflect::Type addr_t = unwrap_option(std::reflect::type_by_name("Address"));
    std::codec::json::JsonValue addr_jv = unwrap(std::codec::json::parse("{\"city\":\"Berlin\",\"country\":\"DE\",\"zip\":10115}"));
    std::reflect::Value dyn_addr = unwrap(std::codec::json::json_to_reflect(addr_t, addr_jv));
    assert(unwrap(unwrap(dyn_addr.get_field("city")).as_string()) == "Berlin", "json_to_reflect dynamic field");
    std::codec::json::JsonValue back_jv = unwrap(std::codec::json::reflect_to_json(dyn_addr));
    assert(unwrap_option(back_jv.get_int("zip")) == 10115, "reflect_to_json dynamic roundtrip (get_int)");
    assert(unwrap_option(back_jv.get_long("zip")) == (10115 as long), "reflect_to_json dynamic roundtrip (get_long)");
}

int main() {
    test_type_inspection();
    test_value_manipulation_and_reconstruction();
    test_attribute_inspection();
    test_json_value_and_reflection_codec();
    test_extra_reflection_and_json_cases();
    std::println("reflection and json tests passed");
    return 0;
}
