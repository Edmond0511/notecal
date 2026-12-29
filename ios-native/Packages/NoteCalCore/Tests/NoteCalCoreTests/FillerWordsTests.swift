import Testing
@testable import NoteCalCore

struct FillerWordsTests {
    @Test(arguments: [
        ("i had a banana", "Banana"), ("I had 2 eggs", "2 eggs"), ("just ate 180g chiken", "180g chiken"), ("had like 2 eggs", "2 eggs"),
        ("I’ve just had an apple", "Apple"), ("ive had some rice", "Rice"), ("i'm eating pho", "Pho"), ("we got the nachos", "Nachos"),
        ("for lunch i had a burrito", "Burrito"), ("today, i had for breakfast 3 eggs", "3 eggs"), ("um so i also had like, um, a big mac", "Big mac"),
        ("for dinner: pasta", "Pasta"), ("lunch was pho", "Pho"), ("Breakfast: 2 eggs", "2 eggs"), ("as a snack 10 almonds", "10 almonds"),
        ("i had a few grapes", "A few grapes"), ("i had a half bagel", "A half bagel"), ("i had about 200g rice", "About 200g rice"),
        ("i  had 500ml water", "500ml water"), ("i had Just Egg", "Just Egg"), ("i had drinking yogurt", "Drinking yogurt"),
    ]) func removesFiller(text: String, food: String) {
        #expect(FillerWords.removed(from: text) == food)
    }

    @Test(arguments: [
        "banana", "2 eggs", "a banana", "some rice", "just egg", "so delicious yogurt", "drinking yogurt", "breakfast burrito", "lunch box ham",
        "dinner roll", "snack bar", "iced coffee", "haddock", "i had", "i had ", "i had no breakfast", "i had nothing", "i had to skip lunch",
        "today's special", "protein shake i had earlier",
    ]) func leavesOtherText(text: String) {
        #expect(FillerWords.removed(from: text) == nil)
    }
}
