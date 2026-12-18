import std.assert;
import std.print;
import std.web;

struct Dog {
    std::string name;
}

struct Cat {
    int lives;
}

union Pet {
    Dog,
    Cat
}

int count_pets(Pet[] pets) {
    return pets.length;
}

int main() {
    // 1. Custom union: unannotated heterogeneous array literal
    auto pets = [Dog{name: "Rex"}, Cat{lives: 9}];
    assert(pets.length == 2, "auto inferred [2]Pet");
    assert(count_pets(pets) == 2, "fixed array [2]Pet converts to Pet[]");
    assert(count_pets([Cat{lives: 7}, Dog{name: "Spot"}]) == 2, "function call with heterogeneous variants");

    std::string desc0 = switch (pets[0]) {
        case Dog d -> d.name
        case Cat c -> "cat"
    };
    assert(desc0 == "Rex", "variant 0 preserved");

    // 2. Custom union: mixed union + variant in both orders
    Pet p = Dog{name: "Fido"};
    auto mixed1 = [p, Cat{lives: 4}];
    auto mixed2 = [Cat{lives: 5}, p];
    assert(mixed1.length == 2 && mixed2.length == 2, "mixed union + variant");

    // 3. Explicit slice and fixed-array types + cast
    Pet[] pet_slice = [Cat{lives: 3}, Dog{name: "Nova"}];
    Pet[2] pet_arr = [Dog{name: "A"}, Cat{lives: 1}];
    auto cast_slice = [Dog{name: "B"}, Cat{lives: 2}] as Pet[];
    assert(pet_slice.length == 2 && pet_arr.length == 2 && cast_slice.length == 2, "explicit union slice/array/cast");

    // 4. If-expr & switch-expr without expected type across different variants
    auto chosen_if = if (false) { yield Dog{name: "X"}; } else { yield Cat{lives: 8}; };
    auto chosen_sw = switch (1) {
        case 0 -> Dog{name: "Y"}
        default -> Cat{lives: 6}
    };
    int lives = switch (chosen_if) {
        case Dog d -> 0
        case Cat c -> c.lives
    };
    assert(lives == 8, "if-expr inferred common union Pet");
    int sw_lives = switch (chosen_sw) {
        case Dog d -> 0
        case Cat c -> c.lives
    };
    assert(sw_lives == 6, "switch-expr inferred common union Pet");

    // 5. std::web::Widget with all heterogeneous forms
    auto w_auto = [
        std::web::Div{id: "d"},
        std::web::Input{id: "inp", value: "hi"},
        std::web::Button{id: "btn", text: "Go"}
    ];
    auto w_mixed1 = [std::web::text("Lead"), std::web::Input{id: "inp2"}];
    auto w_mixed2 = [std::web::Input{id: "inp3"}, std::web::text("Trail")];
    std::web::Widget[] w_slice = [std::web::H1{text: "Title"}, std::web::Input{id: "inp4"}];
    std::web::Widget[2] w_fixed = [std::web::P{text: "Body"}, std::web::Input{id: "inp5"}];

    std::web::Widget frag1 = std::web::fragment([std::web::H1{text: "H"}, std::web::Input{id: "f1"}]);
    std::web::Widget frag2 = std::web::fragment([std::web::text("T"), std::web::Input{id: "f2"}]);
    std::web::Widget box = std::web::Div{
        id: "wrap",
        children: w_auto
    };

    std::string html = std::web::render_widget(box);
    assert(std::string::contains(html, "<div id=\"wrap\"><div id=\"d\"></div><input id=\"inp\""), "rendered Div with w_auto");
    assert(std::string::contains(html, "<button id=\"btn\" type=\"button\""), "rendered Button in w_auto");
    assert(w_mixed1.length == 2 && w_mixed2.length == 2 && w_slice.length == 2 && w_fixed.length == 2, "all web union arrays valid");
    assert(std::string::contains(std::web::render_widget(frag1), "<h1>H</h1><input id=\"f1\""), "fragment heterogeneous call");
    assert(std::string::contains(std::web::render_widget(frag2), "T<input id=\"f2\""), "fragment mixed Widget + Input call");

    std::println("All union array literal & inference tests passed!");
    return 0;
}
