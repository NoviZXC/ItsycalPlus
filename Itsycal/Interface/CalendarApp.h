//
//  CalendarApp.h
//  ItsycalPlus
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Open Calendar.app on a date with the Scripting Bridge, optionally in
// day view. Returns NO if Calendar.app can't be found. (In Objective-C
// because the Scripting Bridge's generated header is.)
BOOL OpenCalendarAppAtDate(NSDate *date, BOOL dayView);

NS_ASSUME_NONNULL_END
